import XCTest

@MainActor
final class NumericSettingsUITests: XCTestCase {
    func testWorkDurationCanBeEditedSteppedAndRelaunched() {
        checkNumericField("workDuration", range: 1...90)
    }

    func testShortBreakDurationCanBeEditedSteppedAndRelaunched() {
        checkNumericField("shortBreakDuration", range: 1...30)
    }

    func testLongBreakDurationCanBeEditedSteppedAndRelaunched() {
        checkNumericField("longBreakDuration", range: 1...60)
    }

    func testSessionsBeforeLongBreakCanBeEditedSteppedAndRelaunched() {
        checkNumericField("sessionsBeforeLongBreak", range: 2...8)
    }

    func testDailyGoalCanBeEditedSteppedAndRelaunched() {
        checkNumericField("dailyGoal", range: 1...20)
    }

    func testIdleThresholdCanBeEditedSteppedAndRelaunched() {
        checkNumericField("idlePauseThreshold", range: 2...30)
    }

    private func checkNumericField(_ name: String, range: ClosedRange<Int>) {
        continueAfterFailure = false
        let ui = PomodoroUI()
        ui.launch()
        ui.openSettings()
        let field = ui.numberField(name)
        let stepper = ui.settings.descendants(matching: .any).matching(identifier: "settings.\(name).stepper").firstMatch
        let minimum = range.lowerBound
        let maximum = range.upperBound

        func edit(_ text: String, commit: XCUIKeyboardKey = .return, expected: Int, line: UInt = #line) {
            ui.reveal(field, line: line)
            ui.replaceText(in: field, with: text)
            ui.app.typeKey(commit, modifierFlags: [])
            ui.assertNumber(field, equals: expected, line: line)
        }

        func step(up: Bool, expected: Int, line: UInt = #line) {
            XCTAssertTrue(stepper.exists, "Missing stepper for \(name)", line: line)
            let y = up ? 0.25 : 0.75
            // An AppKit stepper may expose one accessibility element for both arrows.
            stepper.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y)).click()
            ui.assertNumber(field, equals: expected, line: line)
        }

        edit("\(minimum + 2)", expected: minimum + 2)
        edit("\(minimum + 3)", commit: .tab, expected: minimum + 3)
        edit("", commit: .tab, expected: minimum + 3)
        edit("abc", expected: minimum + 3)
        edit("0", expected: minimum)
        step(up: false, expected: minimum)
        step(up: true, expected: minimum + 1)
        edit("-3", expected: minimum)

        edit("999", expected: maximum)
        step(up: true, expected: maximum)
        step(up: false, expected: maximum - 1)
        step(up: true, expected: maximum)

        ui.replaceText(in: field, with: String(minimum + 3))
        ui.assertNumber(field, equals: minimum + 3)
        step(up: true, expected: minimum + 4)
        ui.replaceText(in: field, with: String(minimum + 2))
        ui.assertNumber(field, equals: minimum + 2)
        step(up: false, expected: minimum + 1)

        ui.app.terminate()
        ui.launch(keepState: true)
        ui.openSettings()
        ui.assertNumber(ui.numberField(name), equals: minimum + 1)
    }
}
