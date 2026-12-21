import XCTest

final class CandleUITests: XCTestCase {
    func testAppLaunchesWithTabs() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"]
        app.launch()
        XCTAssertTrue(app.tabBars.buttons["Рынок"].waitForExistence(timeout: 5))
    }
}
