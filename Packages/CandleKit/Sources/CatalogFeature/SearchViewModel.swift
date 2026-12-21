import Foundation
import Combine
import CoreKit
import Networking
import MarketData

public struct SearchViewState: Equatable {
    public enum Phase: Equatable {
        /// Query shorter than 2 characters: show a hint.
        case idle
        case loading
        case results
        case empty
        case error(String)
    }

    public var query = ""
    public var phase: Phase = .idle
    public var hits: [SearchHit] = []
    public var hasMore = false
    public var isLoadingMore = false
}

/// Server-side search over all exchange shares with debounce and infinite scroll.
@MainActor
public final class SearchViewModel {
    public static let pageSize = 20
    public static let minimumQueryLength = 2

    @Published public private(set) var state = SearchViewState()
    /// Bound to the search bar text.
    @Published public var query = ""
    public var onOpenInstrument: ((Instrument) -> Void)?

    private let repository: MarketRepository
    private let pageSize: Int
    private var searchTask: Task<Void, Never>?
    private var pageTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    public init(
        repository: MarketRepository,
        debounce: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(350),
        pageSize: Int = SearchViewModel.pageSize
    ) {
        self.repository = repository
        self.pageSize = pageSize
        $query
            .dropFirst() // the initial "" must not reset a search started before the first keystroke
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .removeDuplicates()
            .debounce(for: debounce, scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.search($0) }
            .store(in: &cancellables)
    }

    /// Starts a new search, cancelling the previous one.
    public func search(_ text: String) {
        searchTask?.cancel()
        pageTask?.cancel()
        var next = SearchViewState()
        next.query = text
        guard text.count >= Self.minimumQueryLength else {
            state = next
            return
        }
        next.phase = .loading
        state = next
        searchTask = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await repository.search(query: text, start: 0, limit: pageSize)
                guard !Task.isCancelled, state.query == text else { return }
                state.hits = page.items
                state.hasMore = page.hasMore
                state.phase = page.items.isEmpty ? .empty : .results
            } catch {
                let mapped = NetworkError.from(error)
                guard !Task.isCancelled, mapped != .cancelled, state.query == text else { return }
                state.phase = .error(mapped.userMessage)
            }
        }
    }

    /// Loads the next page when the user scrolls near the end.
    public func loadNextPage() {
        guard state.phase == .results, state.hasMore, !state.isLoadingMore else { return }
        let text = state.query
        let start = state.hits.count
        state.isLoadingMore = true
        pageTask = Task { [weak self] in
            guard let self else { return }
            defer { if state.query == text { state.isLoadingMore = false } }
            do {
                let page = try await repository.search(query: text, start: start, limit: pageSize)
                guard !Task.isCancelled, state.query == text else { return }
                let known = Set(state.hits.map(\.id))
                state.hits += page.items.filter { !known.contains($0.id) }
                state.hasMore = page.hasMore && !page.items.isEmpty
            } catch {
                // Keep what is already loaded; the next scroll retries.
                guard state.query == text else { return }
                state.hasMore = NetworkError.from(error) != .cancelled
            }
        }
    }

    public func retry() {
        search(state.query)
    }

    public func select(id: String) {
        guard let hit = state.hits.first(where: { $0.id == id }) else { return }
        onOpenInstrument?(Instrument(
            secid: hit.secid, board: hit.board, shortName: hit.shortName, fullName: hit.fullName, lotSize: 1, decimals: 2
        ))
    }

    /// Waits for in-flight requests (tests).
    public func waitForRequests() async {
        await searchTask?.value
        await pageTask?.value
    }
}
