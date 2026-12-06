import XCTest
import PomodoroCore
@testable import Pomodoro

final class SessionFlowTests: XCTestCase {
    private var h: TestHarness!
    private var vm: TimerViewModel!

    override func setUp() {
        h = TestHarness()
        h.clock.wall = Calendar.current.startOfDay(for: h.clock.wall).addingTimeInterval(12 * 60 * 60)
        vm = h.makeViewModel()
        vm.workDuration = 1
        vm.shortBreakDuration = 2
        vm.longBreakDuration = 3
        vm.workAlarm = AlarmSettings(sound: .silent, volume: 0)
        vm.breakAlarm = AlarmSettings(sound: .silent, volume: 0)
    }

    override func tearDown() {
        vm = nil
        h.tearDown()
    }

    func testManualCompletionWaitsAtZeroForTakeBreakAndStartWork() throws {
        XCTAssertEqual(vm.primaryActionTitle, "Start")
        XCTAssertEqual(vm.skipActionTitle, "Skip")
        vm.start()
        XCTAssertEqual(vm.primaryActionTitle, "Pause")
        let work = try finishSession(.work)
        XCTAssertEqual(work.nextSessionType, .shortBreak)
        XCTAssertEqual(vm.primaryActionTitle, "Break")
        XCTAssertEqual(vm.skipActionTitle, "Skip Break")

        advance(600)
        XCTAssertEqual(vm.pendingCompletion, work)
        XCTAssertEqual(vm.timeRemaining, 0)
        XCTAssertFalse(vm.isRunning)

        vm.takeBreak(work.id)
        assertRunning(.shortBreak, seconds: 120)
        let shortBreak = try finishSession(.shortBreak)
        XCTAssertEqual(shortBreak.nextSessionType, .work)
        XCTAssertEqual(vm.primaryActionTitle, "Work")
        XCTAssertEqual(vm.skipActionTitle, "Skip")

        vm.startWork(shortBreak.id)
        assertRunning(.work, seconds: 60)
    }

    func testSkipBreakDecisionStartsWorkAndKeepsCycleProgress() throws {
        vm.start()
        let work = try finishSession(.work)

        vm.skipBreak(work.id)

        assertRunning(.work, seconds: 60)
        XCTAssertEqual(vm.cycleProgress, 1)
        XCTAssertEqual(vm.todaySessions, 1)
    }

    func testToggleTimerAtZeroTakesBreakThenStartsWork() throws {
        vm.toggleTimer()
        _ = try finishSession(.work)

        vm.toggleTimer()
        assertRunning(.shortBreak, seconds: 120)
        _ = try finishSession(.shortBreak)

        vm.toggleTimer()
        assertRunning(.work, seconds: 60)
    }

    func testSkipDuringRunningSessionsDoesNotRecordUnfinishedWork() {
        vm.start()
        advance(15)
        vm.skip()
        XCTAssertEqual(vm.sessionType, .shortBreak)
        XCTAssertEqual(vm.timeRemaining, 120)
        XCTAssertFalse(vm.isRunning)
        XCTAssertNil(vm.pendingCompletion)
        XCTAssertEqual(vm.todaySessions, 0)
        XCTAssertEqual(vm.cycleProgress, 0)
        XCTAssertTrue(vm.stats.sessionLog.isEmpty)

        vm.start()
        advance(15)
        vm.skip()
        assertRunning(.work, seconds: 60)
        XCTAssertEqual(vm.todaySessions, 0)
        XCTAssertEqual(vm.cycleProgress, 0)
    }

    func testSkipAtZeroAcknowledgesBothWorkAndBreakCompletions() throws {
        vm.start()
        _ = try finishSession(.work)
        vm.skip()
        assertRunning(.work, seconds: 60)

        let work = try finishSession(.work)
        vm.takeBreak(work.id)
        _ = try finishSession(.shortBreak)
        vm.skip()
        assertRunning(.work, seconds: 60)
        XCTAssertEqual(vm.todaySessions, 2)
    }

    func testAutoAdvanceStartsTheNextSessionInBothDirections() {
        vm.autoAdvance = true
        vm.start()
        advance(60)
        assertRunning(.shortBreak, seconds: 120)
        XCTAssertEqual(vm.todaySessions, 1)

        advance(120)
        assertRunning(.work, seconds: 60)
        XCTAssertEqual(vm.todaySessions, 1)
    }

    func testLongBreakFollowsSecondCompletedWorkSession() throws {
        try assertLongBreak(after: 2)
    }

    func testLongBreakFollowsThirdCompletedWorkSession() throws {
        try assertLongBreak(after: 3)
    }

    func testLongBreakFollowsFourthCompletedWorkSession() throws {
        try assertLongBreak(after: 4)
    }

    func testSkippingScheduledLongBreakStartsANewCycle() throws {
        vm.sessionsBeforeLongBreak = 2
        vm.start()
        vm.skipBreak(try finishSession(.work).id)
        let second = try finishSession(.work)
        XCTAssertEqual(second.nextSessionType, .longBreak)

        vm.skipBreak(second.id)
        assertRunning(.work, seconds: 60)
        XCTAssertEqual(vm.cycleProgress, 0)
        XCTAssertEqual(try finishSession(.work).nextSessionType, .shortBreak)
        XCTAssertEqual(vm.cycleProgress, 1)
        XCTAssertEqual(vm.todaySessions, 3)
    }

    func testResetCyclePreservesCurrentSessionAndStatistics() throws {
        vm.sessionsBeforeLongBreak = 2
        vm.start()
        vm.skipBreak(try finishSession(.work).id)
        advance(15)
        XCTAssertEqual(vm.cycleProgress, 1)
        let entry = try XCTUnwrap(vm.stats.sessionLog.first)

        vm.resetCycle()

        assertRunning(.work, seconds: 45)
        XCTAssertEqual(vm.cycleProgress, 0)
        XCTAssertEqual(vm.todaySessions, 1)
        XCTAssertEqual(vm.stats.sessionLog.map(\.id), [entry.id])
        XCTAssertEqual(try finishSession(.work).nextSessionType, .shortBreak)
        XCTAssertEqual(vm.cycleProgress, 1)
    }

    func testWorkExtensionsAddMinutesToTheOriginalStatsEntry() throws {
        vm.taskLabel = "Write release notes"
        vm.start()
        var completion = try finishSession(.work)
        let original = try XCTUnwrap(vm.stats.sessionLog.first)
        var totalMinutes = 1
        XCTAssertEqual(original.durationMinutes, totalMinutes)

        for minutes in [1, 3, 5, 7] {
            vm.extend(completion.id, minutes: minutes)
            assertRunning(.work, seconds: minutes * 60)
            XCTAssertEqual(vm.stats.todayFocusMinutes, totalMinutes)

            completion = try finishSession(.work)
            totalMinutes += minutes
            XCTAssertTrue(completion.isExtension)
            XCTAssertEqual(completion.totalMinutes, totalMinutes)
            XCTAssertEqual(completion.nextSessionType, .shortBreak)
            XCTAssertEqual(vm.cycleProgress, 1)
            XCTAssertEqual(vm.todaySessions, 1)
            XCTAssertEqual(vm.stats.todayFocusMinutes, totalMinutes)
            XCTAssertEqual(vm.stats.sessionLog.map(\.id), [original.id])
            XCTAssertEqual(vm.stats.sessionLog.map(\.durationMinutes), [totalMinutes])
            XCTAssertEqual(vm.stats.sessionLog.map(\.taskLabel), [original.taskLabel])
        }

        let persisted = h.makeViewModel()
        XCTAssertEqual(persisted.todaySessions, 1)
        XCTAssertEqual(persisted.stats.sessionLog.map(\.durationMinutes), [totalMinutes])
    }

    func testBreakExtensionsKeepTheBreakAndLeaveWorkStatsAlone() throws {
        vm.start()
        vm.takeBreak(try finishSession(.work).id)
        var completion = try finishSession(.shortBreak)
        var totalMinutes = 2

        for minutes in [1, 3, 5, 7] {
            vm.extend(completion.id, minutes: minutes)
            assertRunning(.shortBreak, seconds: minutes * 60)

            completion = try finishSession(.shortBreak)
            totalMinutes += minutes
            XCTAssertTrue(completion.isExtension)
            XCTAssertEqual(completion.totalMinutes, totalMinutes)
            XCTAssertEqual(completion.nextSessionType, .work)
            XCTAssertEqual(vm.cycleProgress, 1)
            XCTAssertEqual(vm.todaySessions, 1)
            XCTAssertEqual(vm.stats.todayFocusMinutes, 1)
            XCTAssertEqual(vm.stats.sessionLog.map(\.durationMinutes), [1])
        }
    }

    func testDuplicateAndStaleExtensionIDsAreIgnored() throws {
        vm.start()
        let first = try finishSession(.work)
        vm.extend(first.id, minutes: 1)
        advance(10)

        vm.extend(first.id, minutes: 5)
        assertRunning(.work, seconds: 50)

        let second = try finishSession(.work)
        XCTAssertNotEqual(second.id, first.id)
        vm.extend(first.id, minutes: 5)
        XCTAssertEqual(vm.pendingCompletion, second)
        XCTAssertEqual(vm.timeRemaining, 0)
        XCTAssertFalse(vm.isRunning)
        XCTAssertEqual(second.totalMinutes, 2)

        vm.extend(second.id, minutes: 3)
        assertRunning(.work, seconds: 180)
    }

    func testIdleThresholdInMinutesPausesAndActivityResumesWork() {
        vm.idleDetectionEnabled = true
        vm.idlePauseThreshold = 7
        vm.start()
        advance(12)
        h.idleSeconds = 7 * 60 - 1
        vm.checkIdle()
        assertRunning(.work, seconds: 48)
        XCTAssertFalse(vm.isPausedForIdle)

        h.idleSeconds = 7 * 60 + 1
        vm.checkIdle()
        XCTAssertFalse(vm.isRunning)
        XCTAssertTrue(vm.isPausedForIdle)
        XCTAssertNil(vm.pendingCompletion)
        advance(90)
        XCTAssertEqual(vm.timeRemaining, 48)

        vm.checkIdle()
        XCTAssertTrue(vm.isPausedForIdle)
        h.idleSeconds = 0
        vm.checkIdle()
        assertRunning(.work, seconds: 48)
        XCTAssertFalse(vm.isPausedForIdle)
        advance(4)
        XCTAssertEqual(vm.timeRemaining, 44)
    }

    func testDisabledIdleDetectionDoesNotPauseWork() {
        vm.idleDetectionEnabled = false
        vm.idlePauseThreshold = 2
        vm.start()
        h.idleSeconds = 600

        vm.checkIdle()

        assertRunning(.work, seconds: 60)
        XCTAssertFalse(vm.isPausedForIdle)
    }

    func testIdleDetectionDoesNotPauseShortOrLongBreaks() throws {
        vm.idleDetectionEnabled = true
        vm.idlePauseThreshold = 2
        vm.sessionsBeforeLongBreak = 2
        vm.start()
        vm.takeBreak(try finishSession(.work).id)
        h.idleSeconds = 600

        vm.checkIdle()
        assertRunning(.shortBreak, seconds: 120)
        XCTAssertFalse(vm.isPausedForIdle)

        vm.startWork(try finishSession(.shortBreak).id)
        vm.takeBreak(try finishSession(.work).id)
        vm.checkIdle()
        assertRunning(.longBreak, seconds: 180)
        XCTAssertFalse(vm.isPausedForIdle)
    }

    func testIdleCheckAtTheWorkDeadlineDoesNotPauseTheAutoAdvancedBreak() {
        vm.idleDetectionEnabled = true
        vm.idlePauseThreshold = 2
        vm.autoAdvance = true
        vm.start()
        h.idleSeconds = 180
        h.clock.advance(60)

        // Deliver the idle check first, as can happen when both timer callbacks are due.
        vm.checkIdle()
        vm.refresh()

        XCTAssertEqual(vm.sessionType, .shortBreak)
        XCTAssertEqual(vm.timeRemaining, 120)
        XCTAssertNil(vm.pendingCompletion)
        XCTAssertFalse(vm.isPausedForIdle)
        // Regression: the idle check used to pause the break it had just auto-started.
        XCTAssertTrue(vm.isRunning)
    }

    func testRunningWorkRestoresWithClosedTimeDeducted() throws {
        vm.start()
        vm.skipBreak(try finishSession(.work).id)
        advance(12)
        vm = nil
        h.clock.advance(8)

        vm = h.makeViewModel()
        vm.refresh()

        assertRunning(.work, seconds: 40)
        XCTAssertEqual(vm.cycleProgress, 1)
        XCTAssertEqual(vm.todaySessions, 1)
    }

    func testPausedWorkRestoresWithTheSameTimeAndCycleProgress() throws {
        vm.start()
        vm.skipBreak(try finishSession(.work).id)
        advance(12)
        vm.pause()
        vm = nil
        h.clock.advance(90)

        vm = h.makeViewModel()
        vm.refresh()

        XCTAssertEqual(vm.sessionType, .work)
        XCTAssertEqual(vm.timeRemaining, 48)
        XCTAssertFalse(vm.isRunning)
        XCTAssertNil(vm.pendingCompletion)
        XCTAssertEqual(vm.cycleProgress, 1)
        vm.start()
        assertRunning(.work, seconds: 48)
    }

    func testWorkEndingWhileClosedRecordsExactlyOnceAcrossRelaunches() throws {
        vm.taskLabel = "Restore this session"
        vm.start()
        advance(15)
        vm = nil
        h.clock.advance(90)

        vm = h.makeViewModel()
        vm.refresh()
        let completion = try XCTUnwrap(vm.pendingCompletion)
        let entry = try XCTUnwrap(vm.stats.sessionLog.first)
        XCTAssertEqual(completion.sessionType, .work)
        XCTAssertFalse(vm.isRunning)
        XCTAssertEqual(vm.timeRemaining, 0)
        XCTAssertEqual(vm.cycleProgress, 1)
        XCTAssertEqual(vm.todaySessions, 1)
        XCTAssertEqual(entry.taskLabel, "Restore this session")

        vm.refresh()
        vm = nil
        vm = h.makeViewModel()
        vm.refresh()
        XCTAssertEqual(vm.pendingCompletion, completion)
        XCTAssertEqual(vm.cycleProgress, 1)
        XCTAssertEqual(vm.todaySessions, 1)
        XCTAssertEqual(vm.stats.allTimeSessions, 1)
        XCTAssertEqual(vm.stats.todayFocusMinutes, 1)
        XCTAssertEqual(vm.stats.sessionLog.map(\.id), [entry.id])
    }

    func testStatisticsCountCompletedWorkWithItsLabelAndExcludeBreaks() throws {
        vm.taskLabel = "Draft proposal"
        vm.start()
        advance(59)
        XCTAssertEqual(vm.todaySessions, 0)
        XCTAssertTrue(vm.stats.sessionLog.isEmpty)

        vm.takeBreak(try finishSession(.work).id)
        XCTAssertEqual(vm.todaySessions, 1)
        XCTAssertEqual(vm.stats.sessionLog.map(\.taskLabel), ["Draft proposal"])
        vm.startWork(try finishSession(.shortBreak).id)
        XCTAssertEqual(vm.todaySessions, 1)
        XCTAssertEqual(vm.stats.todayFocusMinutes, 1)

        vm.taskLabel = "Review proposal"
        _ = try finishSession(.work)
        XCTAssertEqual(vm.todaySessions, 2)
        XCTAssertEqual(vm.stats.todayFocusMinutes, 2)
        XCTAssertEqual(vm.stats.sessionLog.map(\.taskLabel), ["Draft proposal", "Review proposal"])
    }

    private func assertLongBreak(after count: Int) throws {
        vm.sessionsBeforeLongBreak = count
        vm.start()
        for completed in 1..<count {
            let work = try finishSession(.work)
            XCTAssertEqual(work.nextSessionType, .shortBreak, "Work completion \(completed) of \(count)")
            XCTAssertEqual(vm.cycleProgress, completed)
            if completed == 1 {
                vm.takeBreak(work.id)
                assertRunning(.shortBreak, seconds: 120)
                vm.skip()
            } else {
                vm.skipBreak(work.id)
            }
            assertRunning(.work, seconds: 60)
            XCTAssertEqual(vm.cycleProgress, completed)
        }

        let work = try finishSession(.work)
        XCTAssertEqual(work.nextSessionType, .longBreak)
        XCTAssertEqual(vm.primaryActionTitle, "Long Break")
        XCTAssertEqual(vm.cycleProgress, count)
        vm.takeBreak(work.id)
        assertRunning(.longBreak, seconds: 180)
        XCTAssertEqual(vm.cycleProgress, count)

        vm.startWork(try finishSession(.longBreak).id)
        assertRunning(.work, seconds: 60)
        XCTAssertEqual(vm.cycleProgress, 0)
        XCTAssertEqual(vm.todaySessions, count)
    }

    private func advance(_ seconds: Int) {
        h.clock.advance(TimeInterval(seconds))
        vm.refresh()
    }

    private func finishSession(_ type: SessionType, file: StaticString = #filePath, line: UInt = #line) throws -> SessionCompletion {
        XCTAssertEqual(vm.sessionType, type, file: file, line: line)
        XCTAssertTrue(vm.isRunning, file: file, line: line)
        advance(vm.timeRemaining)
        XCTAssertFalse(vm.isRunning, file: file, line: line)
        XCTAssertEqual(vm.timeRemaining, 0, file: file, line: line)
        XCTAssertTrue(vm.isAwaitingDecision, file: file, line: line)
        let completion = try XCTUnwrap(vm.pendingCompletion, file: file, line: line)
        XCTAssertEqual(completion.sessionType, type, file: file, line: line)
        XCTAssertFalse(completion.autoAdvanced, file: file, line: line)
        return completion
    }

    private func assertRunning(_ type: SessionType, seconds: Int, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(vm.sessionType, type, file: file, line: line)
        XCTAssertEqual(vm.timeRemaining, seconds, file: file, line: line)
        XCTAssertTrue(vm.isRunning, file: file, line: line)
        XCTAssertNil(vm.pendingCompletion, file: file, line: line)
    }
}
