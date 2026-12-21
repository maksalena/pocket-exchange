import Foundation

/// Cached value with the moment it was stored.
public struct CacheEntry<Value: Codable & Sendable>: Codable, Sendable {
    public let savedAt: Date
    public let value: Value

    public init(savedAt: Date, value: Value) {
        self.savedAt = savedAt
        self.value = value
    }
}

/// Two-level (memory + disk) cache for Codable values. An actor, so reads and writes never race.
public actor DiskCache {
    private let directory: URL?
    private var memory: [String: (savedAt: Date, data: Data)] = [:]
    private let now: @Sendable () -> Date

    /// `directory == nil` keeps everything in memory (tests, UI-test mode).
    public init(directory: URL?, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory = directory
        self.now = now
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
    }

    public static func appDefault() -> DiskCache {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return DiskCache(directory: caches.appendingPathComponent("MarketCache", isDirectory: true))
    }

    public func save<Value: Codable & Sendable>(_ value: Value, for key: String) {
        let entry = CacheEntry(savedAt: now(), value: value)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        memory[key] = (entry.savedAt, data)
        if let url = fileURL(for: key) {
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    public func load<Value: Codable & Sendable>(_ type: Value.Type, for key: String) -> CacheEntry<Value>? {
        if let cached = memory[key], let entry = try? JSONDecoder().decode(CacheEntry<Value>.self, from: cached.data) {
            return entry
        }
        guard let url = fileURL(for: key), let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(CacheEntry<Value>.self, from: data) else { return nil }
        memory[key] = (entry.savedAt, data)
        return entry
    }

    public func removeAll() {
        memory.removeAll()
        guard let directory else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        files.forEach { try? FileManager.default.removeItem(at: $0) }
    }

    /// Size of the on-disk cache in bytes.
    public func diskSize() -> Int {
        guard let directory else { return memory.values.reduce(0) { $0 + $1.data.count } }
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    private func fileURL(for key: String) -> URL? {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
        return directory?.appendingPathComponent(String(safe) + ".json")
    }
}
