import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// Hybrid YouTube signature & `n`-parameter resolver.
/// Runs decipher functions inside Apple's built-in `JavaScriptCore` on-device,
/// and supports an optional remote fallback endpoint if YouTube rotates player JS.
public actor CipherResolver {
    public static let shared = CipherResolver()

    private let session: URLSession
    private var cachedPlayerScript: String?
    private var cachedScriptAt: Date?
    private let cacheTTL: TimeInterval = 6 * 3600

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public struct CipherParts: Sendable {
        public let signature: String
        public let signatureKey: String
        public let baseURL: String
    }

    public static func parseSignatureCipher(_ raw: String) -> CipherParts? {
        var components = URLComponents()
        components.percentEncodedQuery = raw
        guard let items = components.queryItems else { return nil }
        let s = items.first(where: { $0.name == "s" })?.value?.removingPercentEncoding
            ?? items.first(where: { $0.name == "s" })?.value
        let sp = items.first(where: { $0.name == "sp" })?.value ?? "signature"
        let urlStr = items.first(where: { $0.name == "url" })?.value?.removingPercentEncoding
            ?? items.first(where: { $0.name == "url" })?.value
        guard let signature = s, let baseURL = urlStr else { return nil }
        return CipherParts(signature: signature, signatureKey: sp, baseURL: baseURL)
    }

    public func resolveStreamURL(
        directURLString: String?,
        signatureCipher: String?,
        fallbackEndpoint: String? = nil
    ) async -> URL? {
        if let directURLString, let url = URL(string: directURLString) {
            return await deThrottleNParam(url: url, fallbackEndpoint: fallbackEndpoint)
        }
        guard let signatureCipher, let parts = Self.parseSignatureCipher(signatureCipher) else {
            return nil
        }

        // 1. On-device JavaScriptCore decipher
        if let js = await fetchPlayerScript(),
           let deciphered = Self.evaluateDecipher(signature: parts.signature, playerJS: js),
           var comps = URLComponents(string: parts.baseURL) {
            var q = comps.queryItems ?? []
            q.append(URLQueryItem(name: parts.signatureKey, value: deciphered))
            comps.queryItems = q
            if let assembled = comps.url {
                return await deThrottleNParam(url: assembled, fallbackEndpoint: fallbackEndpoint)
            }
        }

        // 2. Optional remote cipher fallback endpoint
        if let fallbackEndpoint, !fallbackEndpoint.isEmpty,
           let resolved = await resolveViaRemoteFallback(
               endpoint: fallbackEndpoint,
               signatureCipher: signatureCipher
           ) {
            return resolved
        }

        return nil
    }

    private func deThrottleNParam(url: URL, fallbackEndpoint: String?) async -> URL {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var items = comps.queryItems,
              let idx = items.firstIndex(where: { $0.name == "n" }),
              let nValue = items[idx].value, !nValue.isEmpty else {
            return url
        }

        if let js = await fetchPlayerScript(),
           let transformed = Self.evaluateNTransform(nValue: nValue, playerJS: js) {
            items[idx].value = transformed
            comps.queryItems = items
            return comps.url ?? url
        }

        if let fallbackEndpoint, !fallbackEndpoint.isEmpty,
           let remote = await resolveNViaRemoteFallback(endpoint: fallbackEndpoint, nValue: nValue) {
            items[idx].value = remote
            comps.queryItems = items
            return comps.url ?? url
        }

        return url
    }

    private func fetchPlayerScript() async -> String? {
        if let cached = cachedPlayerScript,
           let at = cachedScriptAt,
           Date().timeIntervalSince(at) < cacheTTL {
            return cached
        }
        guard let iframeURL = URL(string: "https://www.youtube.com/iframe_api") else { return nil }
        var req = URLRequest(url: iframeURL)
        req.setValue(PlayerClient.webUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (iframeData, _) = try? await session.data(for: req),
              let iframeText = String(data: iframeData, encoding: .utf8),
              let range = iframeText.range(of: #"[a-f0-9]{8}"#, options: .regularExpression) else {
            return nil
        }
        let playerHash = String(iframeText[range])
        let scriptURLString = "https://www.youtube.com/s/player/\(playerHash)/player_ias.vflset/en_US/base.js"
        guard let scriptURL = URL(string: scriptURLString) else { return nil }
        var scriptReq = URLRequest(url: scriptURL)
        scriptReq.setValue(PlayerClient.webUserAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: scriptReq),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let js = String(data: data, encoding: .utf8) else {
            return nil
        }
        cachedPlayerScript = js
        cachedScriptAt = Date()
        return js
    }

    /// Evaluates custom JavaScript decipher helper inside JavaScriptCore.
    public static func evaluateCustomScript(_ script: String, callFunction: String, argument: String) -> String? {
        #if canImport(JavaScriptCore)
        guard let context = JSContext() else { return nil }
        context.evaluateScript(script)
        guard context.exception == nil,
              let fn = context.objectForKeyedSubscript(callFunction),
              !fn.isUndefined,
              let result = fn.call(withArguments: [argument]),
              result.isString else {
            return nil
        }
        return result.toString()
        #else
        return nil
        #endif
    }

    private static func evaluateDecipher(signature: String, playerJS: String) -> String? {
        #if canImport(JavaScriptCore)
        // Extract decipher function name: `.set("alr","yes");c&&(c=fnName(decodeURIComponent(c)))`
        let patterns = [
            #"\b[cs]\s*&&\s*[adf]\.set\([^,]+\s*,\s*encodeURIComponent\(([a-zA-Z0-9$]+)\("#,
            #"\b[a-zA-Z0-9]+\s*&&\s*[a-zA-Z0-9]+\.set\([^,]+\s*,\s*encodeURIComponent\(([a-zA-Z0-9$]+)\("#,
            #"([a-zA-Z0-9$]+)\s*=\s*function\(\s*a\s*\)\s*\{\s*a\s*=\s*a\.split\(\s*""\s*\)"#,
        ]
        guard let fnName = firstCapture(in: playerJS, patterns: patterns) else { return nil }
        let escapedFn = NSRegularExpression.escapedPattern(for: fnName)
        guard let fnBody = firstMatch(
            in: playerJS,
            pattern: "\(escapedFn)=function\\(a\\)\\{.*?return a\\.join\\(\"\"\\)\\};"
        ) else {
            return nil
        }
        guard let objName = firstCapture(in: fnBody, patterns: [#"([a-zA-Z0-9$]+)\.[a-zA-Z0-9$]+\(a,"#]) else {
            return nil
        }
        let escapedObj = NSRegularExpression.escapedPattern(for: objName)
        guard let objBody = firstMatch(
            in: playerJS,
            pattern: "var \(escapedObj)=\\{.*?\\}\\};"
        ) else {
            return nil
        }
        let runner = "\(objBody)\nvar \(fnBody)\nvar __zenith_out = \(fnName)(\(jsQuoted(signature)));"
        guard let ctx = JSContext() else { return nil }
        ctx.evaluateScript(runner)
        guard ctx.exception == nil, let value = ctx.objectForKeyedSubscript("__zenith_out"), value.isString else {
            return nil
        }
        return value.toString()
        #else
        return nil
        #endif
    }

    private static func evaluateNTransform(nValue: String, playerJS: String) -> String? {
        #if canImport(JavaScriptCore)
        let patterns = [
            #"\.get\("n"\)\)&&\(b=([a-zA-Z0-9$]+)(?:\[(\d+)\])?\([a-zA-Z0-9]\)"#,
            #"b=([a-zA-Z0-9$]+)(?:\[(\d+)\])?\(b\)"#,
        ]
        guard let fnName = firstCapture(in: playerJS, patterns: patterns) else { return nil }
        let escapedFn = NSRegularExpression.escapedPattern(for: fnName)
        guard let body = firstMatch(in: playerJS, pattern: "function\\(a\\)\\{var b=a\\.split\\(\"\"\\).*?return b\\.join\\(\"\"\\)\\}") ??
            firstMatch(in: playerJS, pattern: "\(escapedFn)=function\\(a\\)\\{.*?return b\\.join\\(\"\"\\)\\}") else {
            return nil
        }
        let runner = "var __zenith_n = \(body.replacingOccurrences(of: "\(fnName)=", with: ""));\nvar __zenith_out = __zenith_n(\(jsQuoted(nValue)));"
        guard let ctx = JSContext() else { return nil }
        ctx.evaluateScript(runner)
        guard ctx.exception == nil, let out = ctx.objectForKeyedSubscript("__zenith_out"), out.isString else {
            return nil
        }
        let str = out.toString()
        return (str?.isEmpty == false && str?.hasPrefix("enhanced_except_") == false) ? str : nil
        #else
        return nil
        #endif
    }

    private func resolveViaRemoteFallback(endpoint: String, signatureCipher: String) async -> URL? {
        guard let url = URL(string: endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/resolve_cipher") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["signatureCipher": signatureCipher])
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let urlStr = obj["url"] as? String else {
            return nil
        }
        return URL(string: urlStr)
    }

    private func resolveNViaRemoteFallback(endpoint: String, nValue: String) async -> String? {
        guard let url = URL(string: endpoint.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/resolve_n") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["n": nValue])
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj["n"] as? String
    }

    private static func jsQuoted(_ string: String) -> String {
        let escaped = string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        return "\"\(escaped)\""
    }

    private static func firstCapture(in text: String, patterns: [String]) -> String? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { continue }
            let range = NSRange(text.startIndex..., in: text)
            if let match = regex.firstMatch(in: text, options: [], range: range),
               match.numberOfRanges > 1,
               let capRange = Range(match.range(at: 1), in: text) {
                return String(text[capRange])
            }
        }
        return nil
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              let matchRange = Range(match.range, in: text) else {
            return nil
        }
        return String(text[matchRange])
    }
}
