import Foundation
import Combine
import CoreKit
import Networking
import MarketData
import Persistence

/// Everything the catalog screen renders, published as one value so the view never sees a half-updated state.
public struct CatalogViewState: Equatable {
    public enum Phase: Equatable {
        case loading
        case content
        case error(String)
    }

    public var phase: Phase = .loading
    public var indices: [MarketIndex] = []
    public var items: [MarketItem] = []
    public var freshness: Freshness = .live
    public var sort: CatalogSort = .turnover
    /// Non-blocking error shown as a toast while old data stays on screen.
    public var transientError: String?
}

public enum CatalogSort: String, CaseIterable, Sendable {
    case turnover, gainers, losers, name

    public var title: String {
        switch self {
        case .turnover: "По обороту"
        case .gainers: "Лидеры роста"
        case .losers: "Лидеры падения"
        case .name: "По названию"
        }
    }

    public var symbol: String {
        switch self {
        case .turnover: "chart.bar"
        case .gainers: "arrow.up.right"
        case .losers: "arrow.down.right"
        case .name: "textformat"
        }
    }

    func sorted(_ items: [MarketItem]) -> [MarketItem] {
        switch self {
        case .turnover:
            items.sorted { ($0.quote.turnover ?? 0) > ($1.quote.turnover ?? 0) }
        case .gainers:
            items.sorted { ($0.quote.effectiveChangePercent ?? -.infinity) > ($1.quote.effectiveChangePercent ?? -.infinity) }
        case .losers:
            items.sorted { ($0.quote.effectiveChangePercent ?? .infinity) < ($1.quote.effectiveChangePercent ?? .infinity) }
        case .name:
            items.sorted { $0.instrument.shortName.localizedStandardCompare($1.instrument.shortName) == .orderedAscending }
        }
    }
}

@MainActor
public final class CatalogViewModel {
    @Published public private(set) var state = CatalogViewState()

    /// Navigation output, handled by the coordinator.
    public var onOpenInstrument: ((Instrument) -> Void)?

    private let repository: MarketRepository
    private let favorites: FavoritesStore
    private var raw: [MarketItem] = []
    private var loadTask: Task<Void, Never>?
    private var poller: LivePoller?

    public init(
        repository: MarketRepository,
        favorites: FavoritesStore,
        networkStatus: NetworkStatusProviding? = nil,
        refreshInterval: @escaping () -> TimeInterval = { 10 }
    ) {
        self.repository = repository
        self.favorites = favorites
        poller = LivePoller(interval: refreshInterval, networkStatus: networkStatus) { [weak self] in
            await self?.refresh()
        }
    }

    /// Live updates while the screen is visible.
    public func startLive() {
        poller?.start()
    }

    public func stopLive() {
        poller?.stop()
    }

    public var isLive: Bool { poller?.isRunning ?? false }

    public func isFavorite(secid: String) -> Bool {
        favorites.contains(secid)
    }

    /// Returns `true` if the instrument is now in favorites.
    @discardableResult
    public func toggleFavorite(secid: String) -> Bool {
        guard let item = item(secid: secid) else { return false }
        return favorites.toggle(FavoriteItem(secid: item.instrument.secid, board: item.instrument.board, shortName: item.instrument.shortName))
    }

    public func onAppear() {
        guard raw.isEmpty, loadTask == nil else { return }
        loadTask = Task { [weak self] in
            await self?.load()
            self?.loadTask = nil
        }
    }

    /// Full load: cached data first for an instant first paint, then the network.
    public func load() async {
        if raw.isEmpty {
            if let cached = await repository.cachedShares() { apply(shares: cached) }
            if let cachedIndices = await repository.cachedIndices() { state.indices = cachedIndices.value }
            if raw.isEmpty { state.phase = .loading }
        }
        await fetch()
    }

    /// Pull-to-refresh and live polling.
    public func refresh() async {
        await fetch()
    }

    public func retry() {
        state.phase = .loading
        Task { await fetch() }
    }

    public func setSort(_ sort: CatalogSort) {
        guard sort != state.sort else { return }
        state.sort = sort
        state.items = sort.sorted(raw)
    }

    public func select(secid: String) {
        guard let item = raw.first(where: { $0.id == secid }) else { return }
        onOpenInstrument?(item.instrument)
    }

    public func item(secid: String) -> MarketItem? {
        raw.first { $0.id == secid }
    }

    public func dismissTransientError() {
        state.transientError = nil
    }

    private func fetch() async {
        async let sharesResult = capture { try await self.repository.shares() }
        async let indicesResult = capture { try await self.repository.indices() }
        let (shares, indices) = await (sharesResult, indicesResult)

        if case .success(let loaded) = indices { state.indices = loaded.value }
        switch shares {
        case .success(let loaded):
            apply(shares: loaded)
            state.transientError = nil
        case .failure(let error) where error == .cancelled:
            break
        case .failure(let error):
            if raw.isEmpty {
                state.phase = .error(error.userMessage)
            } else {
                state.transientError = error.userMessage
            }
        }
    }

    private func apply(shares loaded: Loaded<[MarketItem]>) {
        raw = loaded.value
        var next = state
        next.items = state.sort.sorted(raw)
        next.freshness = loaded.freshness
        next.phase = .content
        state = next
    }
}

/// Runs an async throwing call and captures the outcome as a `Result` with a mapped error.
func capture<T>(_ body: () async throws -> T) async -> Result<T, NetworkError> {
    do {
        return .success(try await body())
    } catch {
        return .failure(NetworkError.from(error))
    }
}
