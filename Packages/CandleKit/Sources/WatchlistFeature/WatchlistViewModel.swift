import Foundation
import Combine
import CoreKit
import Networking
import MarketData
import Persistence

/// One watchlist row: the saved instrument and its latest quote (nil until loaded).
public struct WatchlistRow: Equatable, Sendable, Identifiable {
    public let favorite: FavoriteItem
    public let item: MarketItem?

    public var id: String { favorite.secid }
}

public struct WatchlistViewState: Equatable {
    public enum Phase: Equatable {
        case empty
        case content
        case error(String)
    }

    public var phase: Phase = .empty
    public var rows: [WatchlistRow] = []
    public var freshness: Freshness?
    public var isLoading = false
    public var transientError: String?
}

@MainActor
public final class WatchlistViewModel {
    @Published public private(set) var state = WatchlistViewState()
    public var onOpenInstrument: ((Instrument) -> Void)?

    private let repository: MarketRepository
    private let favorites: FavoritesStore
    private var quotes: [String: MarketItem] = [:]
    private var cancellables = Set<AnyCancellable>()
    private var poller: LivePoller?
    private var refreshTask: Task<Void, Never>?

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
        favorites.$items
            .sink { [weak self] items in self?.favoritesChanged(items) }
            .store(in: &cancellables)
    }

    public func startLive() {
        poller?.start()
    }

    public func stopLive() {
        poller?.stop()
    }

    /// Loads quotes for every saved instrument.
    public func refresh() async {
        let refs = favorites.items.map(\.ref)
        guard !refs.isEmpty else { return }
        state.isLoading = state.rows.allSatisfy { $0.item == nil }
        let result: Result<Loaded<[MarketItem]>, NetworkError>
        do {
            result = .success(try await repository.quotes(for: refs))
        } catch {
            result = .failure(NetworkError.from(error))
        }
        state.isLoading = false
        switch result {
        case .success(let loaded):
            for item in loaded.value { quotes[item.id] = item }
            state.freshness = loaded.freshness
            state.transientError = nil
            rebuild(favorites.items)
        case .failure(.cancelled):
            break
        case .failure(let error):
            if quotes.isEmpty {
                state.phase = .error(error.userMessage)
            } else {
                state.transientError = error.userMessage
            }
        }
    }

    public func retry() {
        state.phase = favorites.items.isEmpty ? .empty : .content
        refreshTask = Task { await refresh() }
    }

    public func remove(secid: String) {
        favorites.remove(secid: secid)
    }

    public func reorder(_ secids: [String]) {
        favorites.setOrder(secids)
    }

    public func select(secid: String) {
        guard let row = state.rows.first(where: { $0.id == secid }) else { return }
        let instrument = row.item?.instrument ?? Instrument(
            secid: row.favorite.secid, board: row.favorite.board, shortName: row.favorite.shortName,
            fullName: row.favorite.shortName, lotSize: 1, decimals: 2
        )
        onOpenInstrument?(instrument)
    }

    public func dismissTransientError() {
        state.transientError = nil
    }

    private func favoritesChanged(_ items: [FavoriteItem]) {
        rebuild(items)
        let missing = items.contains { quotes[$0.secid] == nil }
        if missing {
            refreshTask?.cancel()
            refreshTask = Task { [weak self] in await self?.refresh() }
        }
    }

    private func rebuild(_ items: [FavoriteItem]) {
        var next = state
        next.rows = items.map { WatchlistRow(favorite: $0, item: quotes[$0.secid]) }
        if items.isEmpty {
            next.phase = .empty
        } else if case .error = next.phase, quotes.isEmpty {
            // keep the error until a successful load
        } else {
            next.phase = .content
        }
        state = next
    }
}
