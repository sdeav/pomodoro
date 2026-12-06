import XCTest
import PomodoroCore
@testable import Pomodoro

/// The app wakes only when something visible can change: once per displayed second while
/// counting down, never while paused, stopped or waiting at zero, and idle checks only
/// when the idle threshold could have been crossed.
final class WakeupSchedulingTests: XCTestCase {
    private var h: TestHarness!
    private var vm: TimerViewModel!

    override func setUp() {
        h = TestHarness()
        vm = h.makeViewModel()
        vm.workDuration = 1
        vm.shortBreakDuration = 2
        vm.idleDetectionEnabled = false
        vm.workAlarm = AlarmSettings(sound: .silent, volume: 0)
        vm.breakAlarm = AlarmSettings(sound: .silent, volume: 0)
    }

    override func tearDown() {
        vm = nil
        h.tearDown()
    }

    func testTickIsScheduledOnlyWhileCountingDown() {
        XCTAssertNil(vm.tickTarget, "stopped")

        vm.start()
        XCTAssertEqual(vm.tickTarget, h.clock.monotonic + 1)
        h.clock.advance(10.25)
        vm.refresh()
        XCTAssertEqual(vm.tickTarget, h.clock.monotonic + 0.75, "aimed at the next whole second")

        vm.pause()
        XCTAssertNil(vm.tickTarget, "paused")

        vm.start()
        XCTAssertEqual(vm.tickTarget, h.clock.monotonic + 0.75, "the fractional second survives a pause")
        h.clock.advance(60)
        vm.refresh()
        XCTAssertNotNil(vm.pendingCompletion)
        XCTAssertNil(vm.tickTarget, "waiting at zero")

        vm.reset()
        XCTAssertNil(vm.tickTarget, "reset")
    }

    func testTimerUpdatesTheDisplayWhenTheSecondChanges() {
        vm.start()
        h.clock.advance(1)
        // Nobody calls refresh(): the scheduled timer has to catch up with the clock by itself.
        wait(until: { self.vm.timeRemaining == 59 }, timeout: 3)
        XCTAssertEqual(vm.tickTarget, h.clock.monotonic + 1)
    }

    /// Views observing the view model (Settings, most of the main window) must not redraw every second.
    func testTickPublishesOnlyTheCountdown() {
        vm.start()
        var modelChanges = 0, countdownChanges = 0
        let model = vm.objectWillChange.sink { modelChanges += 1 }
        let countdown = vm.countdown.objectWillChange.sink { countdownChanges += 1 }
        for _ in 1...3 {
            h.clock.advance(1)
            vm.refresh()
        }
        XCTAssertEqual(vm.timeRemaining, 57)
        XCTAssertEqual(countdownChanges, 3)
        XCTAssertEqual(modelChanges, 0)

        vm.pause()
        XCTAssertGreaterThan(modelChanges, 0, "state changes still reach the view model's observers")
        model.cancel()
        countdown.cancel()
    }

    func testTimerCompletesTheSessionAtItsDeadline() {
        vm.start()
        h.clock.advance(60)
        wait(until: { self.vm.pendingCompletion != nil }, timeout: 3)
        XCTAssertEqual(vm.timeRemaining, 0)
        XCTAssertNil(vm.tickTarget)
    }

    func testAutoAdvanceKeepsTickingIntoTheNextSession() {
        vm.autoAdvance = true
        vm.start()
        h.clock.advance(60.5)
        vm.refresh()
        XCTAssertNil(vm.pendingCompletion)
        XCTAssertEqual(vm.sessionType, .shortBreak)
        // The auto-advanced break starts when the tick notices the completion.
        XCTAssertEqual(vm.tickTarget, h.clock.monotonic + 1)
    }

    func testIdleChecksWaitUntilTheThresholdCouldBeCrossed() {
        vm.idlePauseThreshold = 5
        h.idleSeconds = 60
        vm.idleDetectionEnabled = true
        XCTAssertNil(vm.idleCheckDelay, "nothing to watch while stopped")

        vm.start()
        XCTAssertEqual(vm.idleCheckDelay, 240, "five minutes minus the minute already idle")

        vm.idlePauseThreshold = 2
        XCTAssertEqual(vm.idleCheckDelay, 60, "a new threshold reschedules the check")

        h.idleSeconds = 118
        vm.checkIdle()
        XCTAssertTrue(vm.isRunning)
        XCTAssertEqual(vm.idleCheckDelay, IdlePolicy.resumeThreshold, "never sooner than every few seconds")

        h.idleSeconds = 121
        vm.checkIdle()
        XCTAssertTrue(vm.isPausedForIdle)
        XCTAssertEqual(vm.idleCheckDelay, IdlePolicy.resumeThreshold, "watching for the user's return")

        h.idleSeconds = 0
        vm.checkIdle()
        XCTAssertTrue(vm.isRunning)
        XCTAssertEqual(vm.idleCheckDelay, 120)

        vm.pause()
        XCTAssertNil(vm.idleCheckDelay, "paused by hand")
        vm.start()
        vm.idleDetectionEnabled = false
        XCTAssertNil(vm.idleCheckDelay, "turned off")
    }

    func testIdleChecksStopDuringBreaks() {
        vm.idleDetectionEnabled = true
        vm.start()
        XCTAssertNotNil(vm.idleCheckDelay)
        vm.skip()
        XCTAssertEqual(vm.sessionType, .shortBreak)
        vm.start()
        XCTAssertNil(vm.idleCheckDelay)
    }

    private func wait(until condition: @escaping () -> Bool, timeout: TimeInterval,
                      file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertTrue(condition(), "timed out", file: file, line: line)
    }
}
