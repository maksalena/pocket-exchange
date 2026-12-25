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

    func testAddPositionFromPortfolioTabWithLotValidation() {
        launch()
        app.tabBars.buttons["Портфель"].tap()
        XCTAssertTrue(app.staticTexts["Портфель пуст"].waitForExistence(timeout: 5))
        app.buttons["portfolio.add"].tap()

        let search = app.searchFields["picker.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("газ")
        let gazp = app.cells["instrument.GAZP"]
        XCTAssertTrue(gazp.waitForExistence(timeout: 5))
        gazp.tap()

        let quantity = app.textFields["form.quantity"]
        XCTAssertTrue(quantity.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["form.total"].waitForLabel(containing: "Сумма"))
        XCTAssertEqual(quantity.value as? String, "10")
        quantity.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "15")
        XCTAssertTrue(app.staticTexts["form.issue"].waitForLabel(containing: "кратно лоту"))
        attach("form-lot-issue")
        quantity.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + "20")
        app.buttons["form.save"].tap()

        XCTAssertTrue(app.cells["position.GAZP"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["portfolio.value"].exists || app.cells.element(boundBy: 0).label.contains("Стоимость портфеля"))
        attach("portfolio-one-position")
    }

    func testAddFromDetailThenEditAndDelete() {
        launch()
        let sber = app.cells["instrument.SBER"]
        XCTAssertTrue(sber.waitForExistence(timeout: 5))
        sber.tap()
        let add = app.buttons["detail.addToPortfolio"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        XCTAssertTrue(app.buttons["form.save"].waitForExistence(timeout: 5))
        app.buttons["form.save"].tap()
        XCTAssertTrue(add.waitForLabel(containing: "Докупить"))

        app.tabBars.buttons["Портфель"].tap()
        let position = app.cells["position.SBER"]
        XCTAssertTrue(position.waitForExistence(timeout: 5))
        position.swipeLeft()
        app.buttons["Изменить"].tap()
        let delete = app.buttons["form.delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        attach("form-edit")
        delete.tap()
        XCTAssertTrue(app.staticTexts["Портфель пуст"].waitForExistence(timeout: 5))
    }

    func testSeededPortfolioCardDismissesByTapOutside() {
        launch(["-seedPortfolio", "-startTab", "2"])
        XCTAssertTrue(app.cells["position.SBER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.cells["position.LKOH"].exists)
        attach("portfolio-seeded")
        app.cells["position.SBER"].swipeLeft()
        app.buttons["Изменить"].tap()
        let dimming = app.buttons["card.dimming"]
        XCTAssertTrue(dimming.waitForExistence(timeout: 5))
        dimming.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
        XCTAssertTrue(app.buttons["form.save"].waitForNonExistence(timeout: 5))
        app.cells["position.SBER"].tap()
        XCTAssertTrue(app.buttons["detail.addToPortfolio"].waitForLabel(containing: "Докупить"))
    }

    /// Regression: reordering used to apply a snapshot inside the data source's own apply and crash.
    func testReorderWatchlistInEditMode() {
        launch(["-seedFavorites", "-startTab", "1"])
        let first = app.cells.element(boundBy: 0)
        XCTAssertTrue(first.waitForExistence(timeout: 5))
        let initialFirst = first.identifier
        let third = app.cells.element(boundBy: 2)
        app.buttons["watchlist.edit"].tap()

        // Drag the first row by its reorder handle (trailing edge) below the third row.
        let handle = first.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5))
        handle.press(forDuration: 0.6, thenDragTo: third.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)))

        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertNotEqual(app.cells.element(boundBy: 0).identifier, initialFirst)
        app.buttons["watchlist.edit"].tap()
        let moved = app.cells[initialFirst]
        XCTAssertTrue(moved.exists)
        XCTAssertGreaterThan(moved.frame.minY, app.cells.element(boundBy: 0).frame.minY)
        attach("watchlist-reordered")
    }

    // MARK: - Security

    private func enterCode(_ code: String) {
        for digit in code { app.buttons["pin.key.\(digit)"].tap() }
    }

    func testLockScreenRejectsWrongCodeThenUnlocks() {
        launch(["-pin", "1234"])
        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "Введите код"))
        XCTAssertFalse(app.buttons["pin.cancel"].isHittable)
        XCTAssertFalse(app.buttons["pin.biometrics"].exists && app.buttons["pin.biometrics"].isHittable)
        enterCode("0000")
        XCTAssertTrue(app.staticTexts["pin.message"].waitForLabel(containing: "Осталось попыток: 4"))
        attach("lock-wrong-code")
        enterCode("1234")
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pin.key.1"].waitForNonExistence(timeout: 3))
    }

    func testBiometricUnlockAndFallback() {
        launch(["-pin", "1234", "-biometrics", "success"])
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["pin.key.1"].waitForNonExistence(timeout: 3))

        app.terminate()
        launch(["-pin", "1234", "-biometrics", "fail"])
        let biometrics = app.buttons["pin.biometrics"]
        XCTAssertTrue(biometrics.waitForExistence(timeout: 5))
        attach("lock-faceid")
        biometrics.tap()
        XCTAssertTrue(app.buttons["pin.key.1"].exists)
        enterCode("1234")
        XCTAssertTrue(app.cells["instrument.SBER"].waitForExistence(timeout: 5))
    }

    func testCreatePasscodeInKeychainAndAutoLockAfterBackground() {
        launch(["-keychain", "-autoLock", "0"])
        app.tabBars.buttons["Настройки"].tap()
        let toggle = app.switches["settings.passcode.switch"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        attach("settings-off")
        toggle.tap()

        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "Придумайте код"))
        enterCode("2580")
        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "Повторите код"))
        enterCode("1111")
        XCTAssertTrue(app.staticTexts["pin.message"].waitForLabel(containing: "не совпали"))
        enterCode("2580")
        enterCode("2580")
        XCTAssertTrue(app.cells["settings.changePasscode"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["settings.passcode.switch"].value as? String, "1")
        XCTAssertTrue(app.cells["settings.autoLock"].exists)
        attach("settings-on")

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5))
        app.activate()
        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "Введите код", timeout: 8))
        enterCode("2580")
        XCTAssertTrue(app.cells["settings.changePasscode"].waitForExistence(timeout: 5))
    }

    func testChangeThenDisablePasscode() {
        launch(["-pin", "1111", "-startTab", "3"])
        XCTAssertTrue(app.buttons["pin.key.1"].waitForExistence(timeout: 5))
        enterCode("1111")
        let change = app.cells["settings.changePasscode"]
        XCTAssertTrue(change.waitForExistence(timeout: 5))
        change.tap()
        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "текущий"))
        enterCode("1111")
        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "Придумайте"))
        enterCode("2222")
        enterCode("2222")
        XCTAssertTrue(app.buttons["pin.key.1"].waitForNonExistence(timeout: 5))

        app.switches["settings.passcode.switch"].tap()
        XCTAssertTrue(app.staticTexts["pin.title"].waitForLabel(containing: "текущий"))
        enterCode("1111")
        XCTAssertTrue(app.staticTexts["pin.message"].waitForLabel(containing: "Неверный код"))
        enterCode("2222")
        XCTAssertTrue(app.cells["settings.changePasscode"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.switches["settings.passcode.switch"].value as? String, "0")
    }

    func testCancelPasscodeCreationKeepsSwitchOff() {
        launch(["-startTab", "3"])
        let toggle = app.switches["settings.passcode.switch"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        toggle.tap()
        app.buttons["pin.cancel"].tap()
        XCTAssertTrue(app.buttons["pin.cancel"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(toggle.value as? String, "0")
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
