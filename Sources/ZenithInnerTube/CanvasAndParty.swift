import Foundation
import Observation
import ZenithCore

/// Fetches looping animated album canvas MP4 URLs (Boidu / m8tec compatible endpoints).
public actor CanvasClient {
    public static let shared = CanvasClient()
    private let session: URLSession
    private var cache: [String: URL] = [:]

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetchCanvasURL(title: String, artist: String) async -> URL? {
        let key = "\(artist.lowercased())::\(title.lowercased())"
        if let cached = cache[key] { return cached }

        guard var comps = URLComponents(string: "https://lyrics-api.boidu.dev/canvas") else { return nil }
        comps.queryItems = [
            URLQueryItem(name: "s", value: title),
            URLQueryItem(name: "a", value: artist),
        ]
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let videoStr = (json["canvasUrl"] as? String) ?? (json["url"] as? String),
              let videoURL = URL(string: videoStr) else {
            return nil
        }
        cache[key] = videoURL
        return videoURL
    }
}

/// NTP-style monotonic server clock offset estimator ported from `ServerClock.kt`.
public actor ServerClock {
    private struct Sample {
        let offsetMs: Int64
        let roundTripMs: Int64
        let takenAtMs: Int64
    }

    private var samples: [Sample] = []
    private let window = 12
    private let sampleTTLMs: Int64 = 120_000
    public private(set) var offsetMs: Int64?
    public private(set) var roundTripMs: Int64 = 0

    public init() {}

    public func record(sentAtLocalMs: Int64, serverMs: Int64, receivedAtLocalMs: Int64) {
        let rtt = max(0, receivedAtLocalMs - sentAtLocalMs)
        let midpoint = sentAtLocalMs + rtt / 2
        samples.append(Sample(offsetMs: serverMs - midpoint, roundTripMs: rtt, takenAtMs: receivedAtLocalMs))
        if samples.count > window { samples.removeFirst() }
        let cutoff = receivedAtLocalMs - sampleTTLMs
        let usable = samples.filter { $0.takenAtMs >= cutoff }
        let pool = usable.isEmpty ? samples : usable
        if let best = pool.min(by: { $0.roundTripMs < $1.roundTripMs }) {
            offsetMs = best.offsetMs
            roundTripMs = best.roundTripMs
        }
    }

    public func serverNowMs(localNowMs: Int64 = Int64(ProcessInfo.processInfo.systemUptime * 1000)) -> Int64? {
        offsetMs.map { localNowMs + $0 }
    }

    public func reset() {
        samples.removeAll()
        offsetMs = nil
        roundTripMs = 0
    }
}

/// WebSocket Listen Together party client.
@MainActor
@Observable
public final class ListenTogetherClient {
    public struct PartyMember: Identifiable, Hashable, Sendable {
        public let id: String
        public let displayName: String
        public let isHost: Bool
    }

    public private(set) var isConnected = false
    public private(set) var roomCode: String?
    public private(set) var members: [PartyMember] = []
    public private(set) var lastError: String?

    private var socketTask: URLSessionWebSocketTask?
    private let clock = ServerClock()

    public init() {}

    public func connect(serverURLString: String, roomCode: String, displayName: String) {
        disconnect()
        let cleaned = serverURLString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: "\(cleaned)/ws?room=\(roomCode)&name=\(displayName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? displayName)") else {
            lastError = "Invalid server address"
            return
        }
        let task = URLSession.shared.webSocketTask(with: url)
        self.socketTask = task
        self.roomCode = roomCode
        task.resume()
        isConnected = true
        lastError = nil
        listenLoop()
        sendPing()
    }

    public func disconnect() {
        socketTask?.cancel(with: .normalClosure, reason: nil)
        socketTask = nil
        isConnected = false
        roomCode = nil
        members.removeAll()
    }

    private func sendPing() {
        let localMs = Int64(ProcessInfo.processInfo.systemUptime * 1000)
        let payload = "{\"type\":\"ping\",\"t0\":\(localMs)}"
        socketTask?.send(.string(payload)) { _ in }
    }

    private func listenLoop() {
        socketTask?.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .success(let message):
                    if case .string(let text) = message {
                        await self.handleMessage(text)
                    }
                    self.listenLoop()
                case .failure(let error):
                    self.lastError = error.localizedDescription
                    self.isConnected = false
                }
            }
        }
    }

    private func handleMessage(_ text: String) async {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["type"] as? String else {
            return
        }
        if type == "pong", let t0 = obj["t0"] as? Int64, let serverMs = obj["serverMs"] as? Int64 {
            let t1 = Int64(ProcessInfo.processInfo.systemUptime * 1000)
            await clock.record(sentAtLocalMs: t0, serverMs: serverMs, receivedAtLocalMs: t1)
        } else if type == "members", let list = obj["members"] as? [[String: Any]] {
            self.members = list.compactMap { row in
                guard let id = row["id"] as? String, let name = row["name"] as? String else { return nil }
                return PartyMember(id: id, displayName: name, isHost: row["isHost"] as? Bool ?? false)
            }
        }
    }
}
