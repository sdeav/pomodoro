import AppKit
import XCTest
import PomodoroCore
@testable import Pomodoro

/// Closing the completion panel with X or Escape: the decision stays pending at zero, nothing is
/// recorded, and the panel stays closed for that completion, including across relaunches.
final class CompletionPanelDismissalTests: XCTestCase {
    private var h: TestHarness!
    private var vm: TimerViewModel!

    override func setUp() {
        h = TestHarness()
        h.clock.wall = Calendar.current.startOfDay(for: h.clock.wall).addingTimeInterval(12 * 60 * 60)
        vm = h.makeViewModel()
        vm.workDuration = 1
        vm.shortBreakDuration = 2
        vm.workAlarm = AlarmSettings(sound: .silent, volume: 0)
        vm.breakAlarm = AlarmSettings(sound: .silent, volume: 0)
    }

    override func tearDown() {
        vm = nil
        h.tearDown()
    }

    func testDismissalKeepsTheTimerWaitingAtZeroAndLeavesStatisticsAlone() throws {
        vm.taskLabel = "Write report"
        vm.start()
        let work = try finishSession(.work)
        let stats = StatsSnapshot(vm)

        vm.dismissCompletionPanel(work.id)

        XCTAssertEqual(vm.dismissedCompletionID, work.id)
        assertWaiting(on: work)
        XCTAssertEqual(StatsSnapshot(vm), stats)

        // Time passing never starts, resets or records anything.
        advance(3600)
        XCTAssertEqual(vm.dismissedCompletionID, work.id)
        assertWaiting(on: work)
        XCTAssertEqual(StatsSnapshot(vm), stats)
    }

    func testDismissalSurvivesWakeAndRelaunch() throws {
        vm.start()
        let work = try finishSession(.work)
        let stats = StatsSnapshot(vm)
        vm.dismissCompletionPanel(work.id)

        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil)
        XCTAssertEqual(vm.dismissedCompletionID, work.id)
        assertWaiting(on: work)

        vm = nil
        h.clock.advance(600)
        vm = h.makeViewModel()
        vm.refresh()
        XCTAssertEqual(vm.dismissedCompletionID, work.id)
        assertWaiting(on: work)
        XCTAssertEqual(StatsSnapshot(vm), stats)
    }

    func testPopoverSkipStillStartsWorkAfterDismissal() throws {
        vm.start()
        let work = try finishSession(.work)
        vm.dismissCompletionPanel(work.id)

        XCTAssertEqual(vm.skipActionTitle, "Skip Break")
        vm.skip()
        assertRunning(.work, seconds: 60)
        XCTAssertNil(vm.dismissedCompletionID)
    }

    func testCompletionDecisionsStillWorkBeforeDismissal() throws {
        vm.start()
        let work = try finishSession(.work)
        vm.extend(work.id, minutes: 1)
        assertRunning(.work, seconds: 60)

        let extended = try finishSession(.work)
        vm.takeBreak(extended.id)
        assertRunning(.shortBreak, seconds: 120)

        let shortBreak = try finishSession(.shortBreak)
        vm.startWork(shortBreak.id)
        assertRunning(.work, seconds: 60)

        let secondWork = try finishSession(.work)
        vm.skipBreak(secondWork.id)
        assertRunning(.work, seconds: 60)

        XCTAssertEqual(vm.todaySessions, 2)
        XCTAssertEqual(vm.stats.todayFocusMinutes, 3)
    }

    func testStaleOrMissingCompletionsAreNotDismissed() throws {
        vm.dismissCompletionPanel(1)
        XCTAssertNil(vm.dismissedCompletionID)

        vm.start()
        let work = try finishSession(.work)
        vm.dismissCompletionPanel(work.id + 1)
        XCTAssertNil(vm.dismissedCompletionID)
        XCTAssertNil(h.defaults.object(forKey: "dismissedCompletionID"))
        assertWaiting(on: work)
    }

    func testStoredDismissalForAnotherCompletionIsDiscardedOnLaunch() throws {
        vm.start()
        let work = try finishSession(.work)
        vm = nil
        h.defaults.set(work.id + 7, forKey: "dismissedCompletionID")

        vm = h.makeViewModel()
        XCTAssertNil(vm.dismissedCompletionID)
        XCTAssertNil(h.defaults.object(forKey: "dismissedCompletionID"))
        assertWaiting(on: work)
    }

    // MARK: - Helpers

    private struct StatsSnapshot: Equatable {
        let todaySessions: Int
        let allTimeSessions: Int
        let focusMinutes: Int
        let entryIDs: [UUID]
        let cycleProgress: Int

        init(_ vm: TimerViewModel) {
            todaySessions = vm.todaySessions
            allTimeSessions = vm.stats.allTimeSessions
            focusMinutes = vm.stats.todayFocusMinutes
            entryIDs = vm.stats.sessionLog.map(\.id)
            cycleProgress = vm.cycleProgress
        }
    }

    private func advance(_ seconds: Int) {
        h.clock.advance(TimeInterval(seconds))
        vm.refresh()
    }

    private func finishSession(_ type: SessionType, file: StaticString = #filePath, line: UInt = #line) throws -> SessionCompletion {
        XCTAssertEqual(vm.sessionType, type, file: file, line: line)
        XCTAssertTrue(vm.isRunning, file: file, line: line)
        advance(vm.timeRemaining)
        let completion = try XCTUnwrap(vm.pendingCompletion, file: file, line: line)
        XCTAssertEqual(completion.sessionType, type, file: file, line: line)
        return completion
    }

    private func assertWaiting(on completion: SessionCompletion, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(vm.pendingCompletion, completion, file: file, line: line)
        XCTAssertTrue(vm.isAwaitingDecision, file: file, line: line)
        XCTAssertEqual(vm.sessionType, completion.sessionType, file: file, line: line)
        XCTAssertEqual(vm.timeRemaining, 0, file: file, line: line)
        XCTAssertFalse(vm.isRunning, file: file, line: line)
    }

    private func assertRunning(_ type: SessionType, seconds: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(vm.sessionType, type, file: file, line: line)
        XCTAssertEqual(vm.timeRemaining, seconds, file: file, line: line)
        XCTAssertTrue(vm.isRunning, file: file, line: line)
        XCTAssertNil(vm.pendingCompletion, file: file, line: line)
    }
}
