import CryptoKit
import Foundation
import ZenithCore

/// Manages Google / YouTube Music cookies, `SAPISIDHASH` request signing, and Keychain persistence.
public actor GoogleAuthManager {
    public static let shared = GoogleAuthManager()

    private let keychain: KeychainStore
    private let cookieKey = "zenith.google.cookie"
    private let visitorDataKey = "zenith.google.visitorData"
    private let dataSyncIdKey = "zenith.google.dataSyncId"
    private let accountNameKey = "zenith.google.accountName"

    public init(keychain: KeychainStore = .shared) {
        self.keychain = keychain
    }

    public func isSignedIn() async -> Bool {
        guard let cookie = await keychain.getString(forKey: cookieKey) else { return false }
        return extractCookieValue("SAPISID", from: cookie) != nil
            || extractCookieValue("__Secure-3PAPISID", from: cookie) != nil
    }

    public func saveSession(cookie: String, visitorData: String? = nil, dataSyncId: String? = nil, accountName: String? = nil) async {
        await keychain.setString(cookie, forKey: cookieKey)
        if let visitorData, !visitorData.isEmpty {
            await keychain.setString(visitorData, forKey: visitorDataKey)
        }
        if let dataSyncId, !dataSyncId.isEmpty {
            await keychain.setString(dataSyncId, forKey: dataSyncIdKey)
        }
        if let accountName, !accountName.isEmpty {
            await keychain.setString(accountName, forKey: accountNameKey)
        }
    }

    public func signOut() async {
        await keychain.removeValue(forKey: cookieKey)
        await keychain.removeValue(forKey: visitorDataKey)
        await keychain.removeValue(forKey: dataSyncIdKey)
        await keychain.removeValue(forKey: accountNameKey)
    }

    public func visitorData() async -> String? {
        await keychain.getString(forKey: visitorDataKey)
    }

    public func accountName() async -> String? {
        await keychain.getString(forKey: accountNameKey)
    }

    public func authHeaders(origin: String = PlayerClient.musicOrigin, timestamp: Int64 = Int64(Date().timeIntervalSince1970)) async -> [String: String] {
        var headers: [String: String] = [:]
        guard let cookie = await keychain.getString(forKey: cookieKey), !cookie.isEmpty else {
            if let vd = await keychain.getString(forKey: visitorDataKey) {
                headers["X-Goog-Visitor-Id"] = vd
            }
            return headers
        }
        headers["Cookie"] = cookie
        headers["X-Goog-AuthUser"] = "0"
        if let sapisid = extractCookieValue("SAPISID", from: cookie)
            ?? extractCookieValue("__Secure-3PAPISID", from: cookie) {
            headers["Authorization"] = Self.makeSapisidHash(sapisid: sapisid, origin: origin, timestamp: timestamp)
        }
        if let vd = await keychain.getString(forKey: visitorDataKey) {
            headers["X-Goog-Visitor-Id"] = vd
        }
        if let syncId = await keychain.getString(forKey: dataSyncIdKey) {
            headers["X-Goog-PageId"] = syncId
        }
        return headers
    }

    /// Computes `SAPISIDHASH <ts>_<sha1(ts + " " + sapisid + " " + origin)>`.
    public static func makeSapisidHash(
        sapisid: String,
        origin: String = PlayerClient.musicOrigin,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> String {
        let input = "\(timestamp) \(sapisid) \(origin)"
        let digest = Insecure.SHA1.hash(data: Data(input.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "SAPISIDHASH \(timestamp)_\(hex)"
    }

    public func extractCookieValue(_ name: String, from cookieHeader: String) -> String? {
        for part in cookieHeader.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            let prefix = "\(name)="
            if trimmed.hasPrefix(prefix) {
                let value = String(trimmed.dropFirst(prefix.count))
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }
}
