import XCTest

@MainActor
final class SettingsUITests: XCTestCase {
    func testBehaviorTogglesAndCompletionPanelDisplay() {
        continueAfterFailure = false
        let ui = PomodoroUI()
        ui.launch()
        ui.openSettings()
        let threshold = ui.numberField("idlePauseThreshold")
        let settings: [(name: String, enabledAfterClick: Bool)] = [
            ("autoAdvance", true),
            ("showTaskLabelInMenuBar", true),
            ("idleDetectionEnabled", false),
            ("repeatAlarmUntilAcknowledged", true),
            ("hotkeysEnabled", false),
        ]
        for (name, enabledAfterClick) in settings {
            let toggle = ui.toggle(name)
            let value = toggle.value.map { String(describing: $0) }
            XCTAssertEqual(value, enabledAfterClick ? "1" : "0", name)
        }
        XCTAssertTrue(threshold.waitForNonExistence(timeout: 5))
        _ = ui.toggle("idleDetectionEnabled")
        XCTAssertTrue(threshold.waitForExistence(timeout: 5))

        let display = ui.settings.popUpButtons["settings.completionPanelDisplay"]
        ui.select("Active display", from: display)
        ui.select("Primary display", from: display)
    }

    func testWorkAlarmSoundVolumeAndPreview() {
        checkAlarmControls("workAlarm")
    }

    func testBreakAlarmSoundVolumeAndPreview() {
        checkAlarmControls("breakAlarm")
    }

    private func checkAlarmControls(_ name: String) {
        continueAfterFailure = false
        let ui = PomodoroUI()
        ui.launch()
        ui.openSettings()
        let sound = ui.settings.popUpButtons["settings.\(name).sound"]
        let preview = ui.settings.buttons["settings.\(name).preview"]
        let volume = ui.settings.sliders["settings.\(name).volume"]

        ui.reveal(volume)
        volume.adjust(toNormalizedSliderPosition: 0.2)
        ui.assertRunning()
        XCTAssertEqual(volume.normalizedSliderPosition, 0.2, accuracy: 0.08)

        for title in ["Warm Success Notification", "Crystal Notification Ping",
                      "Game Over Digital Shutdown", "Level Complete Victory"] {
            ui.select(title, from: sound)
            ui.reveal(preview)
            XCTAssertTrue(preview.isEnabled, title)
            preview.click()
            ui.assertRunning()
        }

        ui.select("Silent", from: sound)
        XCTAssertFalse(preview.isEnabled)
        XCTAssertFalse(volume.isEnabled)
    }
}
