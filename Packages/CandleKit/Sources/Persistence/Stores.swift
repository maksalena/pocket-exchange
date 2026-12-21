import Foundation
import Combine
import CoreKit

/// Reads/writes one Codable value as a protected JSON file. `url == nil` keeps it in memory only.
public struct JSONFileStorage<Value: Codable>: Sendable {
    let url: URL?

    public init(url: URL?) {
        self.url = url
    }

    public static func appSupport(_ name: String) -> JSONFileStorage {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return JSONFileStorage(url: base.appendingPathComponent(name))
    }

    public func load() -> Value? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    public func save(_ value: Value) {
        guard let url, let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtection])
    }
}

/// Instrument saved in the watchlist. Keeps the name so the list renders before quotes arrive.
public struct FavoriteItem: Hashable, Codable, Sendable, Identifiable {
    public let secid: String
    public let board: String
    public let shortName: String

    public var id: String { secid }
    public var ref: InstrumentRef { InstrumentRef(secid: secid, board: board) }

    public init(secid: String, board: String, shortName: String) {
        self.secid = secid
        self.board = board
        self.shortName = shortName
    }
}

/// Watchlist with user-defined order.
@MainActor
public final class FavoritesStore {
    @Published public private(set) var items: [FavoriteItem]
    private let storage: JSONFileStorage<[FavoriteItem]>

    public init(storage: JSONFileStorage<[FavoriteItem]>) {
        self.storage = storage
        self.items = storage.load() ?? []
    }

    public func contains(_ secid: String) -> Bool {
        items.contains { $0.secid == secid }
    }

    /// Returns `true` if the item is now in favorites.
    @discardableResult
    public func toggle(_ item: FavoriteItem) -> Bool {
        if contains(item.secid) {
            remove(secid: item.secid)
            return false
        }
        items.insert(item, at: 0)
        persist()
        return true
    }

    public func remove(secid: String) {
        items.removeAll { $0.secid == secid }
        persist()
    }

    public func move(from source: Int, to destination: Int) {
        guard items.indices.contains(source), (0...items.count).contains(destination) else { return }
        let item = items.remove(at: source)
        items.insert(item, at: min(destination, items.count))
        persist()
    }

    public func setOrder(_ secids: [String]) {
        let lookup = Dictionary(uniqueKeysWithValues: items.map { ($0.secid, $0) })
        let reordered = secids.compactMap { lookup[$0] }
        guard reordered.count == items.count else { return }
        items = reordered
        persist()
    }

    private func persist() {
        storage.save(items)
    }
}

/// Demo portfolio positions.
@MainActor
public final class PortfolioStore {
    @Published public private(set) var positions: [Position]
    private let storage: JSONFileStorage<[Position]>

    public init(storage: JSONFileStorage<[Position]>) {
        self.storage = storage
        self.positions = storage.load() ?? []
    }

    /// Adds a position; buying more of an instrument already held averages the price.
    public func add(_ position: Position) {
        if let index = positions.firstIndex(where: { $0.secid == position.secid }) {
            positions[index] = positions[index].merged(with: position)
        } else {
            positions.append(position)
        }
        persist()
    }

    public func update(_ position: Position) {
        guard let index = positions.firstIndex(where: { $0.id == position.id }) else { return }
        positions[index] = position
        persist()
    }

    public func remove(id: UUID) {
        positions.removeAll { $0.id == id }
        persist()
    }

    public func removeAll() {
        positions.removeAll()
        persist()
    }

    private func persist() {
        storage.save(positions)
    }
}

/// How quickly the app locks after going to background.
public enum AutoLockTimeout: Int, CaseIterable, Codable, Sendable {
    case immediately = 0
    case thirtySeconds = 30
    case fiveMinutes = 300

    public var title: String {
        switch self {
        case .immediately: "Сразу"
        case .thirtySeconds: "Через 30 секунд"
        case .fiveMinutes: "Через 5 минут"
        }
    }
}

/// User preferences (non-secret).
@MainActor
public final class SettingsStore {
    @Published public var biometricsEnabled: Bool { didSet { defaults.set(biometricsEnabled, forKey: Keys.biometrics) } }
    @Published public var autoLock: AutoLockTimeout { didSet { defaults.set(autoLock.rawValue, forKey: Keys.autoLock) } }
    /// Quote polling interval in seconds.
    @Published public var refreshInterval: Int { didSet { defaults.set(refreshInterval, forKey: Keys.refresh) } }

    public static let refreshOptions = [5, 10, 30]

    private let defaults: UserDefaults

    private enum Keys {
        static let biometrics = "settings.biometrics"
        static let autoLock = "settings.autoLock"
        static let refresh = "settings.refreshInterval"
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        biometricsEnabled = defaults.bool(forKey: Keys.biometrics)
        autoLock = AutoLockTimeout(rawValue: defaults.object(forKey: Keys.autoLock) as? Int ?? 30) ?? .thirtySeconds
        let refresh = defaults.object(forKey: Keys.refresh) as? Int ?? 10
        refreshInterval = Self.refreshOptions.contains(refresh) ? refresh : 10
    }
}
