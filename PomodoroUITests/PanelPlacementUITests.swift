import AppKit
import XCTest

/// Where the completion panel really appears. Needs two displays; skipped otherwise.
@MainActor
final class PanelPlacementUITests: XCTestCase {
    func testPrimaryDisplayPanelStaysOnPrimaryWhenPointerIsElsewhere() throws {
        let (primary, secondary) = try displays()
        let ui = launch(display: "Primary display")
        startWork(ui, thenMovePointerTo: secondary)
        XCTAssertEqual(screenUnderPanel(ui), primary)
    }

    func testActiveDisplayPanelFollowsThePointer() throws {
        let (_, secondary) = try displays()
        let ui = launch(display: "Active display")
        startWork(ui, thenMovePointerTo: secondary)
        XCTAssertEqual(screenUnderPanel(ui), secondary)
    }

    // MARK: - Helpers

    /// Screen frames in XCUITest coordinates: origin at the primary display's top left, y down.
    private func displays() throws -> (primary: CGRect, secondary: CGRect) {
        let screens = NSScreen.screens
        try XCTSkipIf(screens.count < 2, "Needs a second display")
        let primaryHeight = screens[0].frame.height
        let flipped = screens.map { CGRect(x: $0.frame.minX, y: primaryHeight - $0.frame.maxY,
                                           width: $0.frame.width, height: $0.frame.height) }
        return (flipped[0], flipped[1])
    }

    private func launch(display: String) -> PomodoroUI {
        let ui = PomodoroUI()
        ui.launch(fastClock: true)
        ui.openSettings()
        ui.setNumber("workDuration", to: 2)
        ui.select(display, from: ui.settings.popUpButtons["settings.completionPanelDisplay"])
        ui.closeSettings()
        return ui
    }

    /// Starts a two-minute work session (two seconds at the test clock) and parks the pointer
    /// on `screen` after clicking Start in the popover.
    private func startWork(_ ui: PomodoroUI, thenMovePointerTo screen: CGRect) {
        ui.openPopover()
        ui.popover.buttons["popover.primary"].click()
        CGWarpMouseCursorPosition(CGPoint(x: screen.midX, y: screen.midY))
        ui.waitForPanel("Focus session complete")
    }

    private func screenUnderPanel(_ ui: PomodoroUI) -> CGRect? {
        let (primary, secondary) = (try? displays()) ?? (.zero, .zero)
        let title = ui.app.staticTexts["panel.title"].frame
        let center = CGPoint(x: title.midX, y: title.midY)
        return [primary, secondary].first { $0.contains(center) }
    }
}
