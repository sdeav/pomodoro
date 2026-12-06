import AppKit
import PomodoroCore
import XCTest
@testable import Pomodoro

final class WindowLifecycleTests: XCTestCase {
    func testDismissalReleasesPanelUntilTheNextSessionFinishes() throws {
        let harness = TestHarness()
        defer { harness.tearDown() }
        let viewModel = harness.makeViewModel()
        viewModel.workDuration = 1
        viewModel.shortBreakDuration = 1
        viewModel.workAlarm = AlarmSettings(sound: .silent, volume: 0)
        viewModel.breakAlarm = AlarmSettings(sound: .silent, volume: 0)

        weak var panel: CompletionPanel?
        weak var hostingView: NSView?
        var presentations = 0
        let controller = CompletionPanelController(viewModel: viewModel) { newPanel in
            panel = newPanel
            hostingView = newPanel.contentView?.subviews.first
            presentations += 1
        }
        defer { withExtendedLifetime(controller) {} }

        viewModel.start()
        harness.clock.advance(60)
        viewModel.refresh()
        let work = try XCTUnwrap(viewModel.pendingCompletion)
        flushPanelUpdates()
        XCTAssertEqual(presentations, 1)
        XCTAssertNotNil(panel)
        XCTAssertNotNil(hostingView)

        autoreleasepool { panel?.cancelOperation(nil) }
        flushPanelUpdates()
        XCTAssertNil(panel)
        XCTAssertNil(hostingView)
        XCTAssertEqual(viewModel.pendingCompletion, work)
        XCTAssertEqual(viewModel.dismissedCompletionID, work.id)

        harness.clock.advance(600)
        viewModel.refresh()
        flushPanelUpdates()
        XCTAssertEqual(presentations, 1)

        XCTAssertEqual(viewModel.primaryActionTitle, "Break")
        viewModel.toggleTimer()
        flushPanelUpdates()
        XCTAssertEqual(presentations, 1)
        XCTAssertEqual(viewModel.sessionType, .shortBreak)
        XCTAssertTrue(viewModel.isRunning)

        harness.clock.advance(60)
        viewModel.refresh()
        let shortBreak = try XCTUnwrap(viewModel.pendingCompletion)
        flushPanelUpdates()
        XCTAssertEqual(shortBreak.sessionType, .shortBreak)
        XCTAssertEqual(presentations, 2)
        XCTAssertNotNil(panel)
        XCTAssertNotNil(hostingView)

        autoreleasepool { panel?.close() }
        flushPanelUpdates()
        XCTAssertNil(panel)
        XCTAssertNil(hostingView)
        XCTAssertEqual(viewModel.pendingCompletion, shortBreak)
        XCTAssertEqual(viewModel.dismissedCompletionID, shortBreak.id)

        XCTAssertEqual(viewModel.primaryActionTitle, "Work")
        viewModel.toggleTimer()
        flushPanelUpdates()
        XCTAssertEqual(presentations, 2)
        XCTAssertEqual(viewModel.sessionType, .work)
        XCTAssertTrue(viewModel.isRunning)

        harness.clock.advance(60)
        viewModel.refresh()
        let nextWork = try XCTUnwrap(viewModel.pendingCompletion)
        flushPanelUpdates()
        XCTAssertEqual(nextWork.sessionType, .work)
        XCTAssertEqual(presentations, 3)
        XCTAssertNotNil(panel)
        XCTAssertNotNil(hostingView)

        viewModel.takeBreak(nextWork.id)
        flushPanelUpdates()
        XCTAssertNil(panel)
        XCTAssertNil(hostingView)
        XCTAssertEqual(viewModel.sessionType, .shortBreak)
    }

    func testStatsWindowAndHostingViewAreReleasedAndRecreated() {
        weak var window: NSWindow?
        weak var hostingView: NSView?
        var presentations = 0
        let controller = StatsWindowController { newWindow in
            window = newWindow
            hostingView = newWindow.contentView
            presentations += 1
        }

        for expectedPresentations in 1...2 {
            autoreleasepool { controller.open() }
            XCTAssertNotNil(window)
            XCTAssertNotNil(hostingView)
            XCTAssertEqual(presentations, expectedPresentations)
            autoreleasepool { window?.close() }
            XCTAssertNil(window)
            XCTAssertNil(hostingView)
        }
    }

    private func flushPanelUpdates() {
        let updated = expectation(description: "Completion panel update delivered")
        DispatchQueue.main.async { updated.fulfill() }
        // Drain AppKit's temporary references while the nested test run loop processes the update.
        autoreleasepool { wait(for: [updated], timeout: 1) }
    }
}
