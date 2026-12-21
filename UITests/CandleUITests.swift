import XCTest

@MainActor
final class CandleUITests: XCTestCase {
    private var app = XCUIApplication()

    /// Launches the app with deterministic demo data (no network, nothing persisted).
    private func launch(_ extra: [String] = []) {
        continueAfterFailure = false
        app.launchArguments = ["-uiTesting"] + extra
        app.launch()
    }

    func testCatalogShowsDemoMarket() {
        launch()
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.cells["index.IMOEX"].exists)
    }

    func testOfflineShowsErrorAndBanner() {
        launch(["-offline"])
        XCTAssertTrue(app.buttons["state.retry"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.otherElements["banner.offline"].exists)
    }

    func testAddToFavoritesFromCatalogThenRemove() {
        launch(["-liveTicks"])
        app.tabBars.buttons["Избранное"].tap()
        XCTAssertTrue(app.staticTexts["Здесь будут ваши бумаги"].waitForExistence(timeout: 3))

        app.tabBars.buttons["Рынок"].tap()
        let sber = app.cells["instrument.SBER"]
        XCTAssertTrue(sber.waitForExistence(timeout: 5))
        sber.swipeRight()
        app.buttons["В избранное"].tap()

        app.tabBars.buttons["Избранное"].tap()
        let favorite = app.cells["instrument.SBER"]
        XCTAssertTrue(favorite.waitForExistence(timeout: 5))

        favorite.swipeLeft()
        app.buttons["Удалить"].tap()
        XCTAssertTrue(app.staticTexts["Здесь будут ваши бумаги"].waitForExistence(timeout: 3))
    }

    func testDetailChartInteractionsAndFavorite() {
        launch()
        let sber = app.cells["instrument.SBER"]
        XCTAssertTrue(sber.waitForExistence(timeout: 5))
        sber.tap()

        let chart = app.images["detail.chart"]
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["detail.period"].waitForLabel(containing: "за месяц"))
        attach("detail-month")

        app.segmentedControls["detail.range"].buttons["1Д"].tap()
        XCTAssertTrue(app.staticTexts["detail.period"].waitForLabel(containing: "за день"))
        app.buttons["detail.chartStyle"].tap()
        attach("detail-day-line")

        app.segmentedControls["detail.range"].buttons["1Г"].tap()
        XCTAssertTrue(app.staticTexts["detail.period"].waitForLabel(containing: "за год"))
        app.buttons["detail.chartStyle"].tap()
        chart.pinch(withScale: 3, velocity: 2)
        chart.press(forDuration: 1.2)
        attach("detail-year-zoomed")

        app.buttons["detail.favorite"].tap()
        XCTAssertTrue(app.buttons["detail.favorite"].waitForLabel(containing: "Убрать из избранного"))
        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Избранное"].tap()
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 5))
    }

    func testSearchFindsInstrumentAndOpensIt() {
        launch()
        let field = app.searchFields["catalog.search"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        XCTAssertTrue(app.staticTexts["Поиск по бирже"].waitForExistence(timeout: 3))
        field.typeText("яндекс")
        let hit = app.cells["search.YDEX"]
        XCTAssertTrue(hit.waitForExistence(timeout: 5))
        attach("search-results")
        hit.tap()
        XCTAssertTrue(app.staticTexts["detail.price"].waitForLabel(containing: "120,0"))

        app.navigationBars.buttons.element(boundBy: 0).tap()
        field.buttons.firstMatch.tap() // clear
        field.typeText("zzzz")
        XCTAssertTrue(app.staticTexts["Ничего не нашлось"].waitForExistence(timeout: 5))
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

extension XCUIElement {
    /// Waits until the element's label contains `text`.
    @MainActor
    func waitForLabel(containing text: String, timeout: TimeInterval = 5) -> Bool {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: self)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }
}
