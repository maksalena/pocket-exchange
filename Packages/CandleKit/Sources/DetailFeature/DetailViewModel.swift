import Foundation
import Combine
import CoreKit
import Networking
import MarketData
import Persistence

public struct DetailViewState: Equatable {
    public enum ChartPhase: Equatable {
        case loading
        case content
        case error(String)
    }

    public var instrument: Instrument
    public var item: MarketItem?
    public var range: ChartRange = .month
    public var candles: [Candle] = []
    public var chartPhase: ChartPhase = .loading
    public var chartFreshness: Freshness?
    public var isFavorite = false
    public var holding: Position?
    public var transientError: String?

    /// Change over the selected chart range, in percent.
    public var periodChangePercent: Double? {
        guard let first = candles.first, let last = candles.last, first.open != 0 else { return nil }
        return (last.close - first.open) / first.open * 100
    }

    public var periodTitle: String {
        switch range {
        case .day: "за день"
        case .week: "за неделю"
        case .month: "за месяц"
        case .halfYear: "за полгода"
        case .year: "за год"
        case .fiveYears: "за 5 лет"
        }
    }
}

@MainActor
public final class DetailViewModel {
    @Published public private(set) var state: DetailViewState

    /// Coordinator output: open the "add to portfolio" form.
    public var onAddToPortfolio: ((Instrument, Double?) -> Void)?

    private let repository: MarketRepository
    private let favorites: FavoritesStore
    private var poller: LivePoller?
    private var candlesTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var didAppear = false

    public init(
        instrument: Instrument,
        repository: MarketRepository,
        favorites: FavoritesStore,
        portfolio: PortfolioStore,
        networkStatus: NetworkStatusProviding? = nil,
        refreshInterval: @escaping () -> TimeInterval = { 10 }
    ) {
        self.repository = repository
        self.favorites = favorites
        state = DetailViewState(instrument: instrument)
        state.isFavorite = favorites.contains(instrument.secid)

        favorites.$items
            .map { $0.contains { $0.secid == instrument.secid } }
            .removeDuplicates()
            .sink { [weak self] in self?.state.isFavorite = $0 }
            .store(in: &cancellables)
        portfolio.$positions
            .map { $0.first { $0.secid == instrument.secid } }
            .removeDuplicates()
            .sink { [weak self] in self?.state.holding = $0 }
            .store(in: &cancellables)

        poller = LivePoller(interval: refreshInterval, networkStatus: networkStatus) { [weak self] in
            await self?.liveTick()
        }
    }

    public func onAppear() {
        poller?.start()
        guard !didAppear else { return }
        didAppear = true
        Task { await refreshQuote() }
        loadCandles()
    }

    public func onDisappear() {
        poller?.stop()
    }

    public func selectRange(_ range: ChartRange) {
        guard range != state.range else { return }
        state.range = range
        loadCandles()
    }

    public func retryChart() {
        loadCandles()
    }

    public func toggleFavorite() {
        let instrument = state.instrument
        favorites.toggle(FavoriteItem(secid: instrument.secid, board: instrument.board, shortName: instrument.shortName))
    }

    public func addToPortfolio() {
        onAddToPortfolio?(state.item?.instrument ?? state.instrument, state.item?.quote.price)
    }

    public func dismissTransientError() {
        state.transientError = nil
    }

    /// Loads candles for the current range; a newer request cancels the older one.
    public func loadCandles() {
        candlesTask?.cancel()
        let range = state.range
        let ref = state.instrument.ref
        state.chartPhase = .loading
        candlesTask = Task { [weak self] in
            guard let self else { return }
            do {
                let loaded = try await repository.candles(for: ref, range: range)
                guard !Task.isCancelled, state.range == range else { return }
                state.candles = loaded.value
                state.chartFreshness = loaded.freshness
                state.chartPhase = .content
            } catch {
                let mapped = NetworkError.from(error)
                guard !Task.isCancelled, mapped != .cancelled, state.range == range else { return }
                state.candles = []
                state.chartPhase = .error(mapped.userMessage)
            }
        }
    }

    /// Waits for the current candle request (tests).
    public func waitForCandles() async {
        await candlesTask?.value
    }

    public func refreshQuote() async {
        do {
            let loaded = try await repository.quotes(for: [state.instrument.ref])
            if let item = loaded.value.first {
                state.item = item
                if item.instrument != state.instrument { state.instrument = item.instrument }
            }
        } catch {
            let mapped = NetworkError.from(error)
            if mapped != .cancelled, state.item == nil { state.transientError = mapped.userMessage }
        }
    }

    private func liveTick() async {
        await refreshQuote()
        // Intraday chart follows the market; longer ranges don't change within seconds.
        if state.range == .day, state.chartPhase == .content {
            if let loaded = try? await repository.candles(for: state.instrument.ref, range: .day), state.range == .day {
                state.candles = loaded.value
                state.chartFreshness = loaded.freshness
            }
        }
    }
}
