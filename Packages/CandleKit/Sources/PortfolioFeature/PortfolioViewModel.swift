import Foundation
import Combine
import CoreKit
import Networking
import MarketData
import Persistence

public struct PortfolioViewState: Equatable {
    public enum Phase: Equatable {
        case empty
        case content
    }

    public var phase: Phase = .empty
    public var summary: PortfolioSummary = .empty
    public var freshness: Freshness?
    /// True until the first quotes arrive (values are shown at cost meanwhile).
    public var isPricing = false
    public var transientError: String?
}

@MainActor
public final class PortfolioViewModel {
    @Published public private(set) var state = PortfolioViewState()

    public var onAddPosition: (() -> Void)?
    public var onEditPosition: ((Position) -> Void)?
    public var onOpenInstrument: ((Instrument) -> Void)?

    private let repository: MarketRepository
    private let portfolio: PortfolioStore
    private var quotes: [String: MarketItem] = [:]
    private var poller: LivePoller?
    private var refreshTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    public init(
        repository: MarketRepository,
        portfolio: PortfolioStore,
        networkStatus: NetworkStatusProviding? = nil,
        refreshInterval: @escaping () -> TimeInterval = { 10 }
    ) {
        self.repository = repository
        self.portfolio = portfolio
        poller = LivePoller(interval: refreshInterval, networkStatus: networkStatus) { [weak self] in
            await self?.refresh()
        }
        portfolio.$positions
            .sink { [weak self] positions in self?.positionsChanged(positions) }
            .store(in: &cancellables)
    }

    public func startLive() { poller?.start() }
    public func stopLive() { poller?.stop() }

    public func refresh() async {
        let refs = Array(Set(portfolio.positions.map { InstrumentRef(secid: $0.secid, board: $0.board) }))
        guard !refs.isEmpty else { return }
        do {
            let loaded = try await repository.quotes(for: refs)
            for item in loaded.value { quotes[item.id] = item }
            state.freshness = loaded.freshness
            state.transientError = nil
        } catch {
            let mapped = NetworkError.from(error)
            if mapped != .cancelled { state.transientError = mapped.userMessage }
        }
        state.isPricing = false
        recalculate(portfolio.positions)
    }

    public func add() { onAddPosition?() }

    public func edit(id: UUID) {
        guard let position = portfolio.positions.first(where: { $0.id == id }) else { return }
        onEditPosition?(position)
    }

    public func remove(id: UUID) {
        portfolio.remove(id: id)
    }

    public func open(id: UUID) {
        guard let position = portfolio.positions.first(where: { $0.id == id }) else { return }
        let instrument = quotes[position.secid]?.instrument ?? Instrument(
            secid: position.secid, board: position.board, shortName: position.shortName,
            fullName: position.shortName, lotSize: position.lotSize ?? 1, decimals: 2
        )
        onOpenInstrument?(instrument)
    }

    public func decimals(for secid: String) -> Int {
        quotes[secid]?.instrument.decimals ?? 2
    }

    public func dismissTransientError() {
        state.transientError = nil
    }

    private func positionsChanged(_ positions: [Position]) {
        recalculate(positions)
        if positions.contains(where: { quotes[$0.secid] == nil }) {
            state.isPricing = quotes.isEmpty
            refreshTask?.cancel()
            refreshTask = Task { [weak self] in await self?.refresh() }
        }
    }

    private func recalculate(_ positions: [Position]) {
        var next = state
        next.summary = PortfolioCalculator.summarize(positions, quotes: quotes.mapValues(\.quote))
        next.phase = positions.isEmpty ? .empty : .content
        state = next
    }
}
