import XCTest
import CoreKit
import Networking
import Persistence
import TestSupport
@testable import PortfolioFeature

@MainActor
final class PortfolioViewModelTests: XCTestCase {
    private func store(_ positions: [Position] = []) -> PortfolioStore {
        let store = PortfolioStore(storage: JSONFileStorage(url: nil))
        positions.forEach(store.add)
        return store
    }

    private func repository() -> StubMarketRepository {
        let repository = StubMarketRepository()
        repository.quotesHandler = { refs in
            let wanted = Set(refs.map(\.secid))
            return Loaded(value: DemoMarketService.seeds.filter { wanted.contains($0.secid) }.map { DemoMarketService.item($0) }, freshness: .live)
        }
        return repository
    }

    private let sber = Position(secid: "SBER", board: "TQBR", shortName: "Сбербанк", quantity: 10, averagePrice: 250, lotSize: 1)

    func testEmptyPortfolio() {
        let viewModel = PortfolioViewModel(repository: repository(), portfolio: store())
        XCTAssertEqual(viewModel.state.phase, .empty)
    }

    func testValuesPositionsWithLiveQuotes() async throws {
        let viewModel = PortfolioViewModel(repository: repository(), portfolio: store([sber]))
        XCTAssertEqual(viewModel.state.phase, .content)
        XCTAssertTrue(viewModel.state.isPricing)
        try await waitUntil { !viewModel.state.isPricing }
        XCTAssertEqual(viewModel.state.summary.value, Decimal(string: "2735.4"))
        XCTAssertEqual(viewModel.state.summary.profit, Decimal(string: "235.4"))
        XCTAssertEqual(viewModel.state.freshness, .live)
    }

    func testAddingPositionTriggersQuoteFetch() async throws {
        let portfolio = store([sber])
        let repository = repository()
        let viewModel = PortfolioViewModel(repository: repository, portfolio: portfolio)
        try await waitUntil { !viewModel.state.isPricing }
        portfolio.add(Position(secid: "GAZP", board: "TQBR", shortName: "Газпром", quantity: 100, averagePrice: 100))
        try await waitUntil { viewModel.state.summary.positions.allSatisfy { $0.price != nil } }
        XCTAssertEqual(viewModel.state.summary.positions.first?.position.secid, "GAZP")
    }

    func testRemoveEditOpenOutputs() throws {
        let portfolio = store([sber])
        let viewModel = PortfolioViewModel(repository: repository(), portfolio: portfolio)
        let id = try XCTUnwrap(portfolio.positions.first?.id)
        var edited: Position?
        var opened: Instrument?
        var added = false
        viewModel.onEditPosition = { edited = $0 }
        viewModel.onOpenInstrument = { opened = $0 }
        viewModel.onAddPosition = { added = true }
        viewModel.edit(id: id)
        viewModel.open(id: id)
        viewModel.add()
        XCTAssertEqual(edited?.secid, "SBER")
        XCTAssertEqual(opened?.secid, "SBER")
        XCTAssertTrue(added)
        viewModel.remove(id: id)
        XCTAssertEqual(viewModel.state.phase, .empty)
    }

    func testQuoteFailureKeepsCostValuationAndReports() async throws {
        let repository = StubMarketRepository()
        repository.quotesHandler = { _ in throw NetworkError.offline }
        let viewModel = PortfolioViewModel(repository: repository, portfolio: store([sber]))
        try await waitUntil { !viewModel.state.isPricing }
        XCTAssertEqual(viewModel.state.summary.value, 2500)
        XCTAssertEqual(viewModel.state.transientError, NetworkError.offline.userMessage)
    }
}

@MainActor
final class PositionFormViewModelTests: XCTestCase {
    private let gazp = Instrument(secid: "GAZP", board: "TQBR", shortName: "Газпром", fullName: "Газпром", lotSize: 10, decimals: 2)

    func testAddModePrefillsLotAndPrice() {
        let form = PositionFormViewModel(mode: .add(gazp, suggestedPrice: 87.64), portfolio: PortfolioStore(storage: JSONFileStorage(url: nil)))
        XCTAssertEqual(form.state.quantityText, "10")
        XCTAssertEqual(form.state.priceText, "87,64")
        XCTAssertTrue(form.state.canSave)
        XCTAssertEqual(form.state.totalText.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " "), "Сумма: 876,40 ₽")
        XCTAssertFalse(form.state.canDelete)
    }

    func testLotValidationAndSave() {
        let portfolio = PortfolioStore(storage: JSONFileStorage(url: nil))
        let form = PositionFormViewModel(mode: .add(gazp, suggestedPrice: 87.64), portfolio: portfolio)
        var finished = false
        form.onFinish = { finished = true }
        form.setQuantity("15")
        XCTAssertEqual(form.state.issue, "Количество должно быть кратно лоту — 10 шт.")
        XCTAssertFalse(form.save())
        XCTAssertTrue(portfolio.positions.isEmpty)
        form.setQuantity("20")
        XCTAssertTrue(form.save())
        XCTAssertTrue(finished)
        XCTAssertEqual(portfolio.positions.first?.quantity, 20)
        XCTAssertEqual(portfolio.positions.first?.lotSize, 10)
    }

    func testEmptyFieldHintAppearsOnlyAfterSaveAttempt() {
        let form = PositionFormViewModel(mode: .add(gazp, suggestedPrice: nil), portfolio: PortfolioStore(storage: JSONFileStorage(url: nil)))
        XCTAssertNil(form.state.issue)
        XCTAssertFalse(form.state.canSave)
        form.save()
        XCTAssertEqual(form.state.issue, "Укажите цену покупки")
    }

    func testEditModeUpdatesAndDeletes() throws {
        let portfolio = PortfolioStore(storage: JSONFileStorage(url: nil))
        portfolio.add(Position(secid: "SBER", board: "TQBR", shortName: "Сбербанк", quantity: 10, averagePrice: Decimal(string: "250.5")!))
        let position = try XCTUnwrap(portfolio.positions.first)
        let form = PositionFormViewModel(mode: .edit(position), portfolio: portfolio)
        XCTAssertEqual(form.state.priceText, "250,5")
        XCTAssertTrue(form.state.canDelete)
        form.setQuantity("12")
        XCTAssertTrue(form.save())
        XCTAssertEqual(portfolio.positions.first?.quantity, 12)
        PositionFormViewModel(mode: .edit(portfolio.positions[0]), portfolio: portfolio).delete()
        XCTAssertTrue(portfolio.positions.isEmpty)
    }
}

@MainActor
final class InstrumentPickerViewModelTests: XCTestCase {
    func testLoadsSortedAndFilters() async throws {
        let repository = StubMarketRepository()
        repository.sharesResult = .success(Loaded(value: DemoMarketService.seeds.map { DemoMarketService.item($0) }, freshness: .live))
        let picker = InstrumentPickerViewModel(repository: repository)
        await picker.load()
        XCTAssertEqual(picker.items.first?.instrument.shortName, "Аэрофлот")
        picker.filter = "sber"
        XCTAssertEqual(picker.items.map(\.id), ["SBER"])
        picker.filter = "газ"
        XCTAssertEqual(picker.items.map(\.id), ["GAZP"])
        picker.filter = ""
        XCTAssertEqual(picker.items.count, DemoMarketService.seeds.count)
    }

    func testErrorWhenNothingToShow() async {
        let repository = StubMarketRepository()
        repository.sharesResult = .failure(.offline)
        let picker = InstrumentPickerViewModel(repository: repository)
        await picker.load()
        XCTAssertEqual(picker.error, NetworkError.offline.userMessage)
    }
}
