import Foundation

/// Mirrors upstream Zenith `PlayerClient.kt` so googlevideo media requests carry
/// the exact client identity that minted each URL.
public struct PlayerClient: Sendable, Hashable {
    public let clientName: String
    public let clientVersion: String
    public let userAgent: String
    public let origin: String?

    public var referer: String? {
        origin.map { "\($0)/" }
    }

    public init(clientName: String, clientVersion: String, userAgent: String, origin: String? = nil) {
        self.clientName = clientName
        self.clientVersion = clientVersion
        self.userAgent = userAgent
        self.origin = origin
    }

    public func mediaHeaders() -> [String: String] {
        var headers: [String: String] = ["User-Agent": userAgent]
        if let origin {
            headers["Origin"] = origin
            headers["Referer"] = "\(origin)/"
        }
        return headers
    }

    public func innerTubeContextJSON(visitorData: String? = nil, hl: String = "en", gl: String = "US") -> [String: Any] {
        var client: [String: Any] = [
            "clientName": clientName,
            "clientVersion": clientVersion,
            "hl": hl,
            "gl": gl,
        ]
        if let visitorData, !visitorData.isEmpty {
            client["visitorData"] = visitorData
        }
        if clientName == "IOS" {
            client["deviceMake"] = "Apple"
            client["deviceModel"] = "iPhone16,2"
            client["osName"] = "iPhone"
            client["osVersion"] = "18.5.0.22F76"
        } else if clientName == "ANDROID_VR" {
            client["deviceMake"] = "Oculus"
            client["deviceModel"] = "Quest 3"
            client["androidSdkVersion"] = 32
            client["osName"] = "Android"
            client["osVersion"] = "12L"
        }
        return ["client": client]
    }

    public static let musicOrigin = "https://music.youtube.com"
    public static let youtubeOrigin = "https://www.youtube.com"
    public static let webUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36"

    public static let ios = PlayerClient(
        clientName: "IOS",
        clientVersion: "21.29.1",
        userAgent: "com.google.ios.youtube/21.29.1 (iPhone16,2; U; CPU iOS 18_5 like Mac OS X;)"
    )

    public static let webRemix = PlayerClient(
        clientName: "WEB_REMIX",
        clientVersion: "1.20260707.12.00",
        userAgent: webUserAgent,
        origin: musicOrigin
    )

    public static let androidVR = PlayerClient(
        clientName: "ANDROID_VR",
        clientVersion: "1.65.10",
        userAgent: "com.google.android.apps.youtube.vr.oculus/1.65.10 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"
    )

    public static let web = PlayerClient(
        clientName: "WEB",
        clientVersion: "2.20260708.00.00",
        userAgent: webUserAgent,
        origin: youtubeOrigin
    )

    public static func forStreamURL(_ url: URL) -> PlayerClient {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let name = components.queryItems?.first(where: { $0.name == "c" })?.value?.uppercased() else {
            return .ios
        }
        if name.hasPrefix("IOS") { return .ios }
        if name == "ANDROID_VR" { return .androidVR }
        if name == "WEB_REMIX" { return .webRemix }
        if name.hasPrefix("WEB") || name == "MWEB" { return .web }
        return .ios
    }

    public static func rangeChunkBytes(for url: URL) -> Int64 {
        guard let host = url.host?.lowercased(), host.hasSuffix("googlevideo.com") else {
            return Int64.max
        }
        let clientParam = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "c" })?.value?.uppercased()
        if clientParam == "ANDROID_VR" || (clientParam?.hasPrefix("TVHTML5_SIMPLY") == true) {
            return 512 * 1024
        }
        return 1024 * 1024
    }
}
