import XCTest
import CoreKit
@testable import Persistence

final class DiskCacheTests: XCTestCase {
    private var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testRoundTripSurvivesNewInstance() async {
        let date = Date(timeIntervalSince1970: 1_000)
        let cache = DiskCache(directory: directory, now: { date })
        await cache.save(["a", "b"], for: "list/key")
        let reloaded = DiskCache(directory: directory)
        let entry = await reloaded.load([String].self, for: "list/key")
        XCTAssertEqual(entry?.value, ["a", "b"])
        XCTAssertEqual(entry?.savedAt, date)
    }

    func testMissingKeyAndTypeMismatchReturnNil() async {
        let cache = DiskCache(directory: directory)
        await cache.save(42, for: "n")
        let missing = await cache.load(Int.self, for: "other")
        let mismatch = await cache.load([String].self, for: "n")
        XCTAssertNil(missing)
        XCTAssertNil(mismatch)
    }

    func testRemoveAllClearsMemoryAndDisk() async {
        let cache = DiskCache(directory: directory)
        await cache.save("x", for: "k")
        let sizeBefore = await cache.diskSize()
        XCTAssertGreaterThan(sizeBefore, 0)
        await cache.removeAll()
        let afterClear = await cache.load(String.self, for: "k")
        let sizeAfter = await cache.diskSize()
        XCTAssertNil(afterClear)
        XCTAssertEqual(sizeAfter, 0)
    }

    func testMemoryOnlyCache() async {
        let cache = DiskCache(directory: nil)
        await cache.save("v", for: "k")
        let value = await cache.load(String.self, for: "k")?.value
        XCTAssertEqual(value, "v")
    }
}

final class SecureStoreTests: XCTestCase {
    func testInMemoryStore() throws {
        let store = InMemorySecureStore()
        try store.set(Data([1, 2]), for: "k")
        XCTAssertEqual(try store.data(for: "k"), Data([1, 2]))
        try store.remove("k")
        XCTAssertNil(try store.data(for: "k"))
    }

    func testKeychainStoreRoundTrip() throws {
        let store = KeychainStore(service: "com.maksimova.candle.tests.\(UUID().uuidString)")
        do {
            try store.set(Data("secret".utf8), for: "pin")
        } catch SecureStoreError.unexpectedStatus(let status) where status == errSecMissingEntitlement {
            throw XCTSkip("Keychain is unavailable for host-less test bundles")
        }
        XCTAssertEqual(try store.data(for: "pin"), Data("secret".utf8))
        try store.set(Data("updated".utf8), for: "pin")
        XCTAssertEqual(try store.data(for: "pin"), Data("updated".utf8))
        try store.remove("pin")
        XCTAssertNil(try store.data(for: "pin"))
        XCTAssertNoThrow(try store.remove("pin"))
    }
}

@MainActor
final class StoreTests: XCTestCase {
    private func tempURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
    }

    func testFavoritesToggleMovePersist() {
        let url = tempURL()
        let store = FavoritesStore(storage: JSONFileStorage(url: url))
        XCTAssertTrue(store.toggle(FavoriteItem(secid: "SBER", board: "TQBR", shortName: "Сбер")))
        store.toggle(FavoriteItem(secid: "GAZP", board: "TQBR", shortName: "Газпром"))
        store.toggle(FavoriteItem(secid: "LKOH", board: "TQBR", shortName: "Лукойл"))
        XCTAssertEqual(store.items.map(\.secid), ["LKOH", "GAZP", "SBER"])
        store.move(from: 0, to: 2)
        XCTAssertEqual(store.items.map(\.secid), ["GAZP", "SBER", "LKOH"])
        XCTAssertFalse(store.toggle(FavoriteItem(secid: "SBER", board: "TQBR", shortName: "Сбер")))
        let reloaded = FavoritesStore(storage: JSONFileStorage(url: url))
        XCTAssertEqual(reloaded.items.map(\.secid), ["GAZP", "LKOH"])
        reloaded.setOrder(["LKOH", "GAZP"])
        XCTAssertEqual(reloaded.items.map(\.secid), ["LKOH", "GAZP"])
        reloaded.setOrder(["LKOH"]) // incomplete order is ignored
        XCTAssertEqual(reloaded.items.count, 2)
    }

    func testPortfolioMergesSameInstrument() {
        let store = PortfolioStore(storage: JSONFileStorage(url: tempURL()))
        store.add(Position(secid: "SBER", board: "TQBR", shortName: "Сбер", quantity: 10, averagePrice: 250))
        store.add(Position(secid: "SBER", board: "TQBR", shortName: "Сбер", quantity: 30, averagePrice: 270))
        XCTAssertEqual(store.positions.count, 1)
        XCTAssertEqual(store.positions[0].quantity, 40)
        XCTAssertEqual(store.positions[0].averagePrice, 265)
        var edited = store.positions[0]
        edited.quantity = 5
        store.update(edited)
        XCTAssertEqual(store.positions[0].quantity, 5)
        store.remove(id: edited.id)
        XCTAssertTrue(store.positions.isEmpty)
    }

    func testSettingsDefaultsAndPersistence() {
        let suite = "candle.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let settings = SettingsStore(defaults: defaults)
        XCTAssertFalse(settings.biometricsEnabled)
        XCTAssertEqual(settings.autoLock, .thirtySeconds)
        XCTAssertEqual(settings.refreshInterval, 10)
        settings.biometricsEnabled = true
        settings.autoLock = .immediately
        settings.refreshInterval = 5
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertTrue(reloaded.biometricsEnabled)
        XCTAssertEqual(reloaded.autoLock, .immediately)
        XCTAssertEqual(reloaded.refreshInterval, 5)
        defaults.removePersistentDomain(forName: suite)
    }

    func testMergeWeightedAverageRounds() {
        let a = Position(secid: "A", board: "B", shortName: "A", quantity: 3, averagePrice: 10)
        let b = Position(secid: "A", board: "B", shortName: "A", quantity: 0, averagePrice: 99)
        XCTAssertEqual(a.merged(with: b).averagePrice, 10)
        let c = Position(secid: "A", board: "B", shortName: "A", quantity: 1, averagePrice: 11)
        XCTAssertEqual(a.merged(with: c).averagePrice, Decimal(string: "10.25"))
        let third = Position(secid: "A", board: "B", shortName: "A", quantity: 2, averagePrice: 1).merged(
            with: Position(secid: "A", board: "B", shortName: "A", quantity: 1, averagePrice: 2))
        XCTAssertEqual(third.averagePrice, Decimal(string: "1.333333"))
    }
}
