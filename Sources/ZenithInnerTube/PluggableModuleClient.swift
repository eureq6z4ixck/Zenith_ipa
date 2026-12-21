import Foundation
import ZenithCore

/// Resolves Dolby Atmos (`ec-3` JOC) and Hi-Res Lossless (FLAC/ALAC) streams
/// from user-configured external module endpoints, falling back to YouTube Music.
public actor PluggableModuleClient {
    public static let shared = PluggableModuleClient()
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func testModule(_ module: ExternalModuleConfig) async -> (ok: Bool, message: String) {
        let trimmed = module.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(trimmed)/health") ?? URL(string: trimmed) else {
            return (false, "Invalid module URL")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        if let key = module.apiKeyHeader, !key.isEmpty {
            req.setValue(key, forHTTPHeaderField: "Authorization")
        }
        do {
            let (_, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...399).contains(code) {
                return (true, "Online (HTTP \(code))")
            }
            return (false, "Unexpected HTTP \(code)")
        } catch {
            return (false, error.localizedDescription)
        }
    }

    public func resolveBestStream(
        for track: Track,
        modules: [ExternalModuleConfig],
        allowDolbyAtmos: Bool,
        preferLossless: Bool
    ) async -> AudioStreamInfo? {
        let enabled = modules.filter { $0.isEnabled && !$0.baseURL.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !enabled.isEmpty else { return nil }

        // Pass 1: Dolby Atmos (`ec-3` JOC) if permitted
        if allowDolbyAtmos {
            for module in enabled where module.supportsDolbyAtmos {
                if let stream = await queryModule(module, track: track, requestedQuality: "dolby_atmos"),
                   stream.format.isDolbyAtmos {
                    return stream
                }
            }
        }

        // Pass 2: Hi-Res Lossless FLAC / ALAC
        if preferLossless {
            for module in enabled where module.supportsHiResFLAC {
                if let stream = await queryModule(module, track: track, requestedQuality: "hi_res_lossless"),
                   stream.format.isLossless {
                    return stream
                }
            }
        }

        return nil
    }

    private func queryModule(
        _ module: ExternalModuleConfig,
        track: Track,
        requestedQuality: String
    ) async -> AudioStreamInfo? {
        let base = module.baseURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var comps = URLComponents(string: "\(base)/resolve") else { return nil }
        var items = [
            URLQueryItem(name: "title", value: track.title),
            URLQueryItem(name: "artist", value: track.artistName),
            URLQueryItem(name: "quality", value: requestedQuality),
        ]
        if let isrc = track.isrc, !isrc.isEmpty {
            items.append(URLQueryItem(name: "isrc", value: isrc))
        }
        if track.durationMs > 0 {
            items.append(URLQueryItem(name: "duration", value: String(track.durationMs / 1000)))
        }
        comps.queryItems = items
        guard let url = comps.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 10
        if let key = module.apiKeyHeader, !key.isEmpty {
            req.setValue(key, forHTTPHeaderField: "Authorization")
        }

        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let streamStr = json["url"] as? String,
              let streamURL = URL(string: streamStr) else {
            return nil
        }

        let codec = (json["codec"] as? String)?.lowercased()
        let mime = (json["mimeType"] as? String) ?? (codec == "flac" ? "audio/flac" : "audio/mp4")
        let hasJOC = (json["dolbyAtmos"] as? Bool == true)
            || (codec?.contains("joc") == true)
            || (codec == "dolby-atmos")
        let format = StreamFormat(
            codec: hasJOC ? "eac3-joc" : codec,
            kbps: json["kbps"] as? Int,
            sampleRateHz: json["sampleRateHz"] as? Int,
            bitDepth: json["bitDepth"] as? Int,
            channels: json["channels"] as? Int,
            hasJOCMetadata: hasJOC
        )
        let extraHeaders = (json["headers"] as? [String: String]) ?? [:]
        return AudioStreamInfo(
            url: streamURL,
            mimeType: mime,
            format: format,
            headers: extraHeaders,
            sourceName: module.name
        )
    }
}
