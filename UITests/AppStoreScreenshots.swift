import XCTest

/// Generates App Store screenshots on demo data. Skipped in normal test runs;
/// run `./scripts/appstore-screenshots.sh` (sets APPSTORE_SCREENSHOTS=1).
@MainActor
final class AppStoreScreenshots: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["APPSTORE_SCREENSHOTS"] == "1", "App Store screenshots are generated on demand")
        continueAfterFailure = false
    }

    private func launch(_ extra: [String] = []) {
        app.launchArguments = ["-uiTesting", "-seedFavorites", "-seedPortfolio"] + extra
        app.launch()
    }

    private func capture(_ name: String) {
        sleep(1)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testScreenshots() {
        launch()
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 10))
        capture("01-market")

        app.cells["instrument.SBER"].tap()
        XCTAssertTrue(app.images["detail.chart"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["detail.period"].waitForLabel(containing: "за месяц"))
        capture("02-chart")

        app.navigationBars.buttons.element(boundBy: 0).tap()
        app.tabBars.buttons["Портфель"].tap()
        XCTAssertTrue(app.cells["position.SBER"].waitForExistence(timeout: 10))
        capture("03-portfolio")

        app.tabBars.buttons["Избранное"].tap()
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 10))
        capture("04-watchlist")

        app.terminate()
        launch(["-pin", "1234", "-biometrics", "fail"])
        XCTAssertTrue(app.buttons["pin.key.1"].waitForExistence(timeout: 10))
        app.buttons["pin.key.1"].tap()
        app.buttons["pin.key.2"].tap()
        capture("05-lock")
    }
}
