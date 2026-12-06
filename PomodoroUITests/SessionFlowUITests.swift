import XCTest

@MainActor
final class SessionFlowUITests: XCTestCase {
    func testTakeBreakAndStartWorkFromTheCompletionPanel() {
        let ui = launchWithOneMinuteWork { $0.setNumber("shortBreakDuration", to: 1) }
        beginWorkAndWaitForPanel(ui)

        clickPanelButton("panel.primary", titled: "Take Break", in: ui)
        ui.waitForPanel("Short break over")
        XCTAssertFalse(ui.app.buttons["panel.secondary"].exists)

        clickPanelButton("panel.primary", titled: "Start Work", in: ui)
        ui.waitForPanel("Focus session complete")
    }

    func testSkipBreakStartsAnotherWorkSession() {
        let ui = launchWithOneMinuteWork { $0.setNumber("sessionsBeforeLongBreak", to: 2) }
        beginWorkAndWaitForPanel(ui)
        XCTAssertEqual(ui.app.buttons["panel.primary"].label, "Take Break")

        clickPanelButton("panel.secondary", titled: "Skip Break", in: ui)
        // The long-break offer distinguishes the second completion from the first panel.
        let longBreakOffer = ui.app.buttons.matching(identifier: "panel.primary")
            .matching(NSPredicate(format: "label == %@", "Take Long Break")).firstMatch
        XCTAssertTrue(longBreakOffer.waitForExistence(timeout: 8))
        ui.waitForPanel("Focus session complete")
    }

    func testLongBreakIsOfferedAfterTheSecondWorkSession() {
        let ui = launchWithOneMinuteWork {
            $0.setNumber("sessionsBeforeLongBreak", to: 2)
            $0.setNumber("shortBreakDuration", to: 1)
            $0.setNumber("longBreakDuration", to: 1)
        }
        beginWorkAndWaitForPanel(ui)
        clickPanelButton("panel.primary", titled: "Take Break", in: ui)
        ui.waitForPanel("Short break over")
        clickPanelButton("panel.primary", titled: "Start Work", in: ui)
        ui.waitForPanel("Focus session complete")

        clickPanelButton("panel.primary", titled: "Take Long Break", in: ui)
        ui.waitForPanel("Long break over")
    }

    func testOneMinuteQuickExtension() {
        checkQuickExtension(minutes: 1)
    }

    func testThreeMinuteQuickExtension() {
        checkQuickExtension(minutes: 3)
    }

    func testFiveMinuteQuickExtension() {
        checkQuickExtension(minutes: 5)
    }

    func testCustomExtension() {
        let ui = launchWithOneMinuteWork()
        beginWorkAndWaitForPanel(ui)
        let customMinutes = ui.app.textFields["panel.customMinutes"]
        let extend = ui.app.buttons["panel.extendCustom"]
        XCTAssertFalse(extend.isEnabled)
        customMinutes.click()
        customMinutes.typeText("7")
        XCTAssertTrue(extend.isEnabled)
        extend.click()

        assertExtendedCompletion(in: ui, by: 7)
    }

    func testAutoAdvanceRunsShortBreakWithoutShowingThePanel() {
        let ui = launchWithOneMinuteWork {
            $0.setNumber("shortBreakDuration", to: 15)
            $0.toggle("autoAdvance")
        }
        ui.openPopover()
        ui.popover.buttons["popover.primary"].click()

        let shortBreak = ui.popover.staticTexts.matching(identifier: "popover.session")
            .matching(NSPredicate(format: "value == %@ OR label == %@", "Short Break", "Short Break")).firstMatch
        XCTAssertTrue(shortBreak.waitForExistence(timeout: 8))
        XCTAssertEqual(ui.popover.buttons["popover.primary"].label, "Pause")
        XCTAssertEqual(ui.popover.staticTexts["popover.status"].value as? String, "in progress")
        XCTAssertFalse(ui.panelTitle.exists)
        ui.assertRunning()
    }

    func testSilenceStopsTheAlarmAndLeavesThePanelPending() {
        let ui = launchWithOneMinuteWork {
            $0.setNumber("shortBreakDuration", to: 15)
            $0.toggle("repeatAlarmUntilAcknowledged")
            let volume = $0.settings.sliders["settings.workAlarm.volume"]
            $0.reveal(volume)
            volume.adjust(toNormalizedSliderPosition: 0.1)
            XCTAssertGreaterThan(volume.normalizedSliderPosition, 0)
        }
        beginWorkAndWaitForPanel(ui)
        let silence = ui.app.buttons["panel.silence"]
        XCTAssertTrue(silence.waitForExistence(timeout: 5))

        silence.click()

        XCTAssertTrue(silence.waitForNonExistence(timeout: 5))
        ui.waitForPanel("Focus session complete")
        ui.openPopover()
        XCTAssertEqual(ui.popover.staticTexts["popover.time"].value as? String, "00:00")
        ui.closePopover()
        clickPanelButton("panel.primary", titled: "Take Break", in: ui)
        XCTAssertTrue(ui.panelTitle.waitForNonExistence(timeout: 4))
    }

    private func launchWithOneMinuteWork(_ configure: (PomodoroUI) -> Void = { _ in }) -> PomodoroUI {
        continueAfterFailure = false
        let ui = PomodoroUI()
        ui.launch(fastClock: true)
        ui.openSettings()
        ui.setNumber("workDuration", to: 1)
        configure(ui)
        ui.closeSettings()
        return ui
    }

    private func beginWorkAndWaitForPanel(_ ui: PomodoroUI, file: StaticString = #filePath, line: UInt = #line) {
        ui.openPopover(file: file, line: line)
        let time = ui.popover.staticTexts["popover.time"]
        XCTAssertEqual(time.value as? String, "01:00", file: file, line: line)
        ui.popover.buttons["popover.primary"].click()
        ui.waitForPanel("Focus session complete", file: file, line: line)
        ui.openPopover(file: file, line: line)
        XCTAssertEqual(time.value as? String, "00:00", file: file, line: line)
        ui.closePopover(file: file, line: line)
    }

    private func clickPanelButton(_ id: String, titled title: String, in ui: PomodoroUI,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let button = ui.app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 5), file: file, line: line)
        XCTAssertEqual(button.label, title, file: file, line: line)
        button.click()
        ui.assertRunning(file: file, line: line)
    }

    private func checkQuickExtension(minutes: Int, file: StaticString = #filePath, line: UInt = #line) {
        let ui = launchWithOneMinuteWork()
        beginWorkAndWaitForPanel(ui, file: file, line: line)
        clickPanelButton("panel.extend\(minutes)", titled: "+\(minutes)", in: ui, file: file, line: line)
        assertExtendedCompletion(in: ui, by: minutes, file: file, line: line)
    }

    private func assertExtendedCompletion(in ui: PomodoroUI, by minutes: Int,
                                          file: StaticString = #filePath, line: UInt = #line) {
        ui.waitForPanel("Extended focus complete", timeout: Double(minutes + 8), file: file, line: line)
        let message = ui.app.staticTexts.matching(NSPredicate(format: "value BEGINSWITH %@", "\(1 + minutes) min focused.")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: 5), file: file, line: line)
    }
}
