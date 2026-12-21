import XCTest
import CoreKit
import Networking
import TestSupport
@testable import CatalogFeature

@MainActor
final class SearchViewModelTests: XCTestCase {
    /// 45 fake hits for "газ", served in pages.
    private func pagedRepository() -> StubMarketRepository {
        let repository = StubMarketRepository()
        let all = (0..<45).map { SearchHit(secid: "G\($0)", shortName: "Газ \($0)", fullName: "Газ \($0) ПАО", board: "TQBR") }
        repository.searchHandler = { query, start, limit in
            guard query == "газ" else { return Page(items: [], start: start, hasMore: false) }
            let slice = Array(all.dropFirst(start).prefix(limit))
            return Page(items: slice, start: start, hasMore: start + slice.count < all.count)
        }
        return repository
    }

    func testShortQueryStaysIdleWithoutRequests() async throws {
        let repository = pagedRepository()
        let viewModel = SearchViewModel(repository: repository, debounce: .milliseconds(1))
        viewModel.query = "г"
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(viewModel.state.phase, .idle)
        XCTAssertTrue(repository.calls.isEmpty)
    }

    func testDebounceCollapsesTypingIntoOneRequest() async throws {
        let repository = pagedRepository()
        let viewModel = SearchViewModel(repository: repository, debounce: .milliseconds(80))
        for text in ["г", "га", "газ", " газ "] { viewModel.query = text }
        try await waitUntil { viewModel.state.phase == .results }
        XCTAssertEqual(repository.calls, ["search:газ:0"])
        XCTAssertEqual(viewModel.state.hits.count, 20)
        XCTAssertTrue(viewModel.state.hasMore)
    }

    func testPaginationAppendsUntilExhausted() async throws {
        let viewModel = SearchViewModel(repository: pagedRepository(), debounce: .milliseconds(1))
        viewModel.search("газ")
        await viewModel.waitForRequests()
        viewModel.loadNextPage()
        viewModel.loadNextPage() // ignored while a page is loading
        await viewModel.waitForRequests()
        XCTAssertEqual(viewModel.state.hits.count, 40)
        viewModel.loadNextPage()
        await viewModel.waitForRequests()
        XCTAssertEqual(viewModel.state.hits.count, 45)
        XCTAssertFalse(viewModel.state.hasMore)
        XCTAssertFalse(viewModel.state.isLoadingMore)
        XCTAssertEqual(Set(viewModel.state.hits.map(\.id)).count, 45)
    }

    func testEmptyAndErrorStates() async {
        let repository = pagedRepository()
        let viewModel = SearchViewModel(repository: repository, debounce: .milliseconds(1))
        viewModel.search("xyz")
        await viewModel.waitForRequests()
        XCTAssertEqual(viewModel.state.phase, .empty)

        repository.searchHandler = { _, _, _ in throw NetworkError.offline }
        viewModel.search("газ")
        await viewModel.waitForRequests()
        XCTAssertEqual(viewModel.state.phase, .error(NetworkError.offline.userMessage))

        repository.searchHandler = { _, start, _ in
            Page(items: [SearchHit(secid: "GAZP", shortName: "Газпром", fullName: "Газпром", board: "TQBR")], start: start, hasMore: false)
        }
        viewModel.retry()
        await viewModel.waitForRequests()
        XCTAssertEqual(viewModel.state.phase, .results)
    }

    func testNewQueryDiscardsSlowOldResult() async throws {
        let repository = pagedRepository()
        repository.delay = 0.2
        let viewModel = SearchViewModel(repository: repository, debounce: .milliseconds(1))
        viewModel.search("газ")
        viewModel.search("xyz")
        await viewModel.waitForRequests()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(viewModel.state.query, "xyz")
        XCTAssertEqual(viewModel.state.phase, .empty)
        XCTAssertTrue(viewModel.state.hits.isEmpty)
    }

    func testClearingQueryResetsToIdle() async {
        let viewModel = SearchViewModel(repository: pagedRepository(), debounce: .milliseconds(1))
        viewModel.search("газ")
        await viewModel.waitForRequests()
        viewModel.search("")
        XCTAssertEqual(viewModel.state, SearchViewState())
    }

    func testSelectOpensInstrumentWithBoard() async {
        let viewModel = SearchViewModel(repository: pagedRepository(), debounce: .milliseconds(1))
        viewModel.search("газ")
        await viewModel.waitForRequests()
        var opened: Instrument?
        viewModel.onOpenInstrument = { opened = $0 }
        viewModel.select(id: "G3@TQBR")
        XCTAssertEqual(opened?.secid, "G3")
        XCTAssertEqual(opened?.board, "TQBR")
    }
}
