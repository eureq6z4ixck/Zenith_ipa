import Foundation

/// LRU Disk Cache with eviction protection for Lossless and Dolby Atmos (`ec-3` JOC) entries.
public actor DiskCacheManager {
    public static let shared = DiskCacheManager()

    public struct EntryMetadata: Codable, Sendable {
        public let key: String
        public let filename: String
        public let byteCount: Int64
        public let tier: AudioQualityTier
        public var lastAccessed: Date
    }

    private let baseDirectory: URL
    private let maxUnprotectedBytes: Int64
    private var index: [String: EntryMetadata] = [:]
    private let indexURL: URL
    private let fm = FileManager.default

    public init(
        folderName: String = "ZenithDiskCache",
        maxUnprotectedBytes: Int64 = 1_500_000_000
    ) {
        let fileManager = FileManager.default
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.baseDirectory = caches.appendingPathComponent(folderName, isDirectory: true)
        self.indexURL = baseDirectory.appendingPathComponent("index.json")
        self.maxUnprotectedBytes = maxUnprotectedBytes
        try? fileManager.createDirectory(at: baseDirectory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode([String: EntryMetadata].self, from: data) {
            self.index = decoded
        }
    }

    public func cachedURL(for key: String) -> URL? {
        guard var meta = index[key] else { return nil }
        let url = baseDirectory.appendingPathComponent(meta.filename)
        guard fm.fileExists(atPath: url.path) else {
            index.removeValue(forKey: key)
            persistIndex()
            return nil
        }
        meta.lastAccessed = Date()
        index[key] = meta
        persistIndex()
        return url
    }

    public func store(data: Data, for key: String, fileExtension: String, tier: AudioQualityTier) throws -> URL {
        let safeName = "\(abs(key.hashValue))_\(UUID().uuidString.prefix(8)).\(fileExtension)"
        let url = baseDirectory.appendingPathComponent(safeName)
        try data.write(to: url, options: .atomic)
        let meta = EntryMetadata(
            key: key,
            filename: safeName,
            byteCount: Int64(data.count),
            tier: tier,
            lastAccessed: Date()
        )
        index[key] = meta
        evictIfNeeded()
        persistIndex()
        return url
    }

    public func storeBrowseJSON<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        _ = try? store(data: data, for: "browse:\(key)", fileExtension: "json", tier: .standard)
    }

    public func loadBrowseJSON<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let url = cachedURL(for: "browse:\(key)"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(type, from: data)
    }

    public func totalBytes() -> (protected: Int64, unprotected: Int64) {
        var prot: Int64 = 0
        var unprot: Int64 = 0
        for meta in index.values {
            if meta.tier.isProtectedFromCacheEviction {
                prot += meta.byteCount
            } else {
                unprot += meta.byteCount
            }
        }
        return (prot, unprot)
    }

    public func clearUnprotected() {
        for (key, meta) in index where !meta.tier.isProtectedFromCacheEviction {
            try? fm.removeItem(at: baseDirectory.appendingPathComponent(meta.filename))
            index.removeValue(forKey: key)
        }
        persistIndex()
    }

    private func evictIfNeeded() {
        var unprotected = index.values
            .filter { !$0.tier.isProtectedFromCacheEviction }
            .sorted { $0.lastAccessed < $1.lastAccessed }
        var total = unprotected.reduce(Int64(0)) { $0 + $1.byteCount }
        while total > maxUnprotectedBytes, let victim = unprotected.first {
            try? fm.removeItem(at: baseDirectory.appendingPathComponent(victim.filename))
            index.removeValue(forKey: victim.key)
            total -= victim.byteCount
            unprotected.removeFirst()
        }
    }

    private func persistIndex() {
        if let data = try? JSONEncoder().encode(index) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }
}
