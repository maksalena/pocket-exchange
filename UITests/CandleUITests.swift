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
}
