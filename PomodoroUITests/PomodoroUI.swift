import XCTest

@MainActor
final class PomodoroUI {
    let app: XCUIApplication

    var statusItem: XCUIElement { app.statusItems.firstMatch }
    var popover: XCUIElement { app.popovers.firstMatch }
    var settings: XCUIElement { app.windows["Pomodoro Settings"] }
    var panelTitle: XCUIElement { app.staticTexts["panel.title"] }

    init(app: XCUIApplication? = nil) {
        self.app = app ?? XCUIApplication()
    }

    func launch(keepState: Bool = false, fastClock: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        app.launchArguments = ["-UITesting"]
        if fastClock { app.launchArguments += ["-UITestingClockScale", "60"] }
        if keepState { app.launchArguments.append("-UITestingKeepState") }
        app.launch()
        XCTAssertTrue(statusItem.waitForExistence(timeout: 10), file: file, line: line)
        assertRunning(file: file, line: line)
    }

    func openPopover(file: StaticString = #filePath, line: UInt = #line) {
        if !popover.exists { statusItem.click() }
        XCTAssertTrue(popover.waitForExistence(timeout: 5), file: file, line: line)
    }

    func closePopover(file: StaticString = #filePath, line: UInt = #line) {
        if popover.exists { statusItem.click() }
        XCTAssertTrue(popover.waitForNonExistence(timeout: 5), file: file, line: line)
    }

    func openSettings(file: StaticString = #filePath, line: UInt = #line) {
        openPopover(file: file, line: line)
        popover.buttons["popover.settings"].click()
        XCTAssertTrue(settings.waitForExistence(timeout: 5), file: file, line: line)
    }

    func closeSettings(file: StaticString = #filePath, line: UInt = #line) {
        settings.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5), file: file, line: line)
    }

    func reveal(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let scrollView = settings.scrollViews.firstMatch
        XCTAssertTrue(scrollView.waitForExistence(timeout: 5), file: file, line: line)
        if isVisible(element, in: scrollView) { return }

        scrollView.scroll(byDeltaX: 0, deltaY: 2500)
        for _ in 0..<6 {
            if isVisible(element, in: scrollView) { return }
            scrollView.scroll(byDeltaX: 0, deltaY: -330)
        }
        XCTAssertTrue(isVisible(element, in: scrollView), "Could not reveal \(element)", file: file, line: line)
    }

    func numberField(_ name: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let field = settings.textFields["settings.\(name)"]
        reveal(field, file: file, line: line)
        return field
    }

    func setNumber(_ name: String, to number: Int, file: StaticString = #filePath, line: UInt = #line) {
        let field = numberField(name, file: file, line: line)
        replaceText(in: field, with: String(number))
        app.typeKey(XCUIKeyboardKey.return, modifierFlags: [])
        assertNumber(field, equals: number, file: file, line: line)
    }

    func replaceText(in field: XCUIElement, with text: String) {
        field.click()
        app.typeKey("a", modifierFlags: .command)
        if text.isEmpty {
            app.typeKey(XCUIKeyboardKey.delete, modifierFlags: [])
        } else {
            field.typeText(text)
        }
    }

    func assertNumber(_ field: XCUIElement, equals number: Int,
                      file: StaticString = #filePath, line: UInt = #line) {
        assertRunning(file: file, line: line)
        XCTAssertEqual(field.value as? String, String(number), field.identifier, file: file, line: line)
    }

    @discardableResult
    func toggle(_ name: String, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let toggle = settings.descendants(matching: .any).matching(identifier: "settings.\(name)").firstMatch
        reveal(toggle, file: file, line: line)
        toggle.click()
        assertRunning(file: file, line: line)
        return toggle
    }

    func select(_ title: String, from popup: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        reveal(popup, file: file, line: line)
        popup.click()
        let item = app.menuItems[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), file: file, line: line)
        item.click()
        assertRunning(file: file, line: line)
        XCTAssertTrue(popup.value as? String == title || popup.label == title,
                      "Expected \(title) for \(popup.identifier), got \(popup.value ?? popup.label)", file: file, line: line)
    }

    func waitForPanel(_ title: String, timeout: TimeInterval = 8, file: StaticString = #filePath, line: UInt = #line) {
        let matchingTitle = app.staticTexts.matching(identifier: "panel.title")
            .matching(NSPredicate(format: "value == %@", title)).firstMatch
        XCTAssertTrue(matchingTitle.waitForExistence(timeout: timeout), "Expected panel titled \(title)", file: file, line: line)
        assertRunning(file: file, line: line)
    }

    func assertRunning(file: StaticString = #filePath, line: UInt = #line) {
        // The crash regression check: alive is what matters, another window may briefly have focus.
        XCTAssertTrue([.runningForeground, .runningBackground].contains(app.state),
                      "App is not running (state \(app.state.rawValue))", file: file, line: line)
    }

    private func isVisible(_ element: XCUIElement, in scrollView: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let frame = element.frame
        return scrollView.frame.contains(CGPoint(x: frame.midX, y: frame.midY))
    }
}
