import Foundation
import XCTest
@testable import PomodoroCore

final class PomodoroTimerEngineTests: XCTestCase {
    private let durations = TimerDurations(
        workMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsBeforeLongBreak: 4
    )

    func testCountdownUsesDeadlineAndRoundsDisplayUp() {
        var engine = PomodoroTimerEngine(durations: durations)
        XCTAssertEqual(engine.phase, .ready)
        XCTAssertEqual(engine.remaining(at: 80), 1_500)
        XCTAssertEqual(engine.displaySeconds(at: 80), 1_500)
        XCTAssertEqual(engine.progress(at: 80), 0)

        engine.start(at: 100)
        engine.start(at: 110)
        XCTAssertEqual(engine.phase, .running(deadline: 1_600))
        XCTAssertEqual(engine.remaining(at: 850), 750)
        XCTAssertEqual(engine.displaySeconds(at: 850), 750)
        XCTAssertEqual(engine.progress(at: 850), 0.5)
        XCTAssertEqual(engine.remaining(at: 1_599.75), 0.25)
        XCTAssertEqual(engine.displaySeconds(at: 1_599.75), 1)
        XCTAssertEqual(engine.tick(at: 1_599.75), [])
        XCTAssertEqual(engine.remaining(at: 1_600), 0)
        XCTAssertEqual(engine.displaySeconds(at: 1_601), 0)
        XCTAssertEqual(engine.progress(at: 1_601), 1)
    }

    func testNextDisplayChangeIsWhenTheShownSecondDrops() {
        var engine = PomodoroTimerEngine(durations: durations)
        XCTAssertNil(engine.nextDisplayChange(after: 80), "nothing counts down before start")

        engine.start(at: 100)
        // 25:00 shows until a full second has passed, then every whole second after.
        XCTAssertEqual(engine.nextDisplayChange(after: 100), 101)
        XCTAssertEqual(engine.nextDisplayChange(after: 100.25), 101)
        XCTAssertEqual(engine.nextDisplayChange(after: 850.5), 851)
        XCTAssertEqual(engine.nextDisplayChange(after: 1_599.75), 1_600, "the last second ends at the deadline")
        XCTAssertEqual(engine.nextDisplayChange(after: 1_601), 1_601, "an overdue completion is due now")

        // Each change lands exactly where the displayed second drops.
        for now in stride(from: 100.0, to: 1_600, by: 37.3) {
            let change = engine.nextDisplayChange(after: now)!
            XCTAssertGreaterThan(change, now)
            XCTAssertLessThanOrEqual(change - now, 1)
            XCTAssertEqual(engine.displaySeconds(at: change), engine.displaySeconds(at: now) - 1)
            XCTAssertEqual(engine.displaySeconds(at: change - 0.001), engine.displaySeconds(at: now))
        }

        // A fractional pause shifts the phase of the whole-second boundaries.
        engine.pause(at: 110.25)
        XCTAssertNil(engine.nextDisplayChange(after: 200))
        engine.start(at: 200)
        XCTAssertEqual(engine.nextDisplayChange(after: 200), 200.75)
    }

    func testPauseAndResumePreserveFractionalRemainingAcrossLargeGap() {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 100)
        engine.pause(at: 110.25)
        XCTAssertEqual(engine.phase, .paused(remaining: 1_489.75))
        XCTAssertEqual(engine.remaining(at: 100_000), 1_489.75)
        XCTAssertEqual(engine.displaySeconds(at: 100_000), 1_490)
        XCTAssertEqual(engine.tick(at: 100_000), [])

        engine.start(at: 100_000)
        XCTAssertEqual(engine.phase, .running(deadline: 101_489.75))
        XCTAssertEqual(engine.remaining(at: 100_000), 1_489.75)
        XCTAssertEqual(engine.remaining(at: 101_489.5), 0.25)
        XCTAssertEqual(engine.tick(at: 101_489.5), [])
        XCTAssertEqual(engine.tick(at: 101_489.75).count, 2)
        XCTAssertEqual(engine.phase, .awaitingDecision)
    }

    func testPauseAtOrAfterDeadlineLeavesCompletionForNextTick() {
        for now in [1_500.0, 1_501.0] {
            var engine = PomodoroTimerEngine(durations: durations)
            engine.start(at: 0)
            engine.pause(at: now)
            XCTAssertEqual(engine.phase, .running(deadline: 1_500), "Pause at \(now)")
            XCTAssertEqual(engine.tick(at: now).count, 2)
            XCTAssertEqual(engine.phase, .awaitingDecision)
        }
    }

    func testManualCompletionEmitsExpectedEventsAndWaitsForDecision() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        XCTAssertFalse(engine.autoAdvance)
        engine.start(at: 0)

        let events = engine.tick(at: 1_500)
        let completion = try XCTUnwrap(engine.pendingCompletion)
        XCTAssertEqual(events, [.workSessionRecorded(minutes: 25), .completed(completion)])
        XCTAssertEqual(completion.sessionType, .work)
        XCTAssertEqual(completion.nextSessionType, .shortBreak)
        XCTAssertEqual(completion.totalMinutes, 25)
        XCTAssertFalse(completion.isExtension)
        XCTAssertFalse(completion.autoAdvanced)
        XCTAssertEqual(engine.phase, .awaitingDecision)
        XCTAssertEqual(engine.remaining(at: 1_500), 0)
        XCTAssertEqual(engine.completedInCycle, 1)

        engine.start(at: 1_501)
        XCTAssertEqual(engine.tick(at: 1_501), [])
        XCTAssertEqual(engine.tick(at: 100_000), [])
        XCTAssertEqual(engine.phase, .awaitingDecision)
        XCTAssertEqual(engine.pendingCompletion, completion)
    }

    func testLateTickEmitsOneCompletion() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 10)

        let events = engine.tick(at: 100_000)
        let completion = try XCTUnwrap(engine.pendingCompletion)
        XCTAssertEqual(events, [.workSessionRecorded(minutes: 25), .completed(completion)])
        XCTAssertEqual(engine.tick(at: 100_000), [])
        XCTAssertEqual(engine.tick(at: 100_001), [])
        XCTAssertEqual(engine.completedInCycle, 1)
    }

    func testDecisionActionsRequireAwaitingDecision() {
        var engine = PomodoroTimerEngine(durations: durations)
        assertDecisionActionsRejected(engine, at: 0)
        engine.start(at: 0)
        assertDecisionActionsRejected(engine, at: 10)
        engine.pause(at: 10)
        assertDecisionActionsRejected(engine, at: 20)
    }

    func testTakeBreakAndStartWorkRequireMatchingSessionAndCompletionID() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        let workID = try XCTUnwrap(engine.pendingCompletion?.id)

        XCTAssertFalse(engine.takeBreak(at: 1_500, completionID: workID + 1))
        XCTAssertFalse(engine.skipBreak(at: 1_500, completionID: workID + 1))
        XCTAssertFalse(engine.extend(byMinutes: 3, at: 1_500, completionID: workID + 1))
        XCTAssertFalse(engine.startWork(at: 1_500, completionID: workID))
        XCTAssertTrue(engine.takeBreak(at: 1_500, completionID: workID))
        XCTAssertEqual(engine.sessionType, .shortBreak)
        XCTAssertEqual(engine.phase, .running(deadline: 1_800))
        XCTAssertFalse(engine.takeBreak(at: 1_501, completionID: workID))

        _ = engine.tick(at: 1_800)
        let breakID = try XCTUnwrap(engine.pendingCompletion?.id)
        XCTAssertNotEqual(breakID, workID)
        XCTAssertFalse(engine.takeBreak(at: 1_800, completionID: breakID))
        XCTAssertFalse(engine.skipBreak(at: 1_800, completionID: breakID))
        XCTAssertFalse(engine.startWork(at: 1_800, completionID: workID))
        XCTAssertTrue(engine.startWork(at: 1_800, completionID: breakID))
        XCTAssertFalse(engine.startWork(at: 1_801, completionID: breakID))
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.phase, .running(deadline: 3_300))
    }

    func testSkipBreakImmediatelyStartsWorkAndRejectsDoublePress() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        let completionID = try XCTUnwrap(engine.pendingCompletion?.id)

        XCTAssertTrue(engine.skipBreak(at: 1_510, completionID: completionID))
        XCTAssertFalse(engine.skipBreak(at: 1_520, completionID: completionID))
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.phase, .running(deadline: 3_010))
        XCTAssertNil(engine.pendingCompletion)
    }

    func testWorkExtensionsAccumulateDurationWithoutRecordingAnotherSession() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        let workID = try XCTUnwrap(engine.pendingCompletion?.id)

        XCTAssertTrue(engine.extend(byMinutes: 3, at: 1_510, completionID: workID))
        XCTAssertFalse(engine.extend(byMinutes: 3, at: 1_511, completionID: workID))
        XCTAssertNil(engine.pendingCompletion)
        XCTAssertEqual(engine.phase, .running(deadline: 1_690))
        XCTAssertEqual(engine.totalDuration, 1_680)
        XCTAssertEqual(engine.remaining(at: 1_600), 90)
        XCTAssertEqual(engine.progress(at: 1_600), 1_590.0 / 1_680, accuracy: 0.000_001)
        XCTAssertEqual(engine.tick(at: 1_689), [])

        let firstEvents = engine.tick(at: 1_690)
        let firstExtension = try XCTUnwrap(engine.pendingCompletion)
        XCTAssertEqual(firstEvents, [.workSessionExtended(minutes: 3), .completed(firstExtension)])
        XCTAssertTrue(firstExtension.isExtension)
        XCTAssertEqual(firstExtension.totalMinutes, 28)
        XCTAssertEqual(engine.completedInCycle, 1)
        XCTAssertFalse(engine.extend(byMinutes: 5, at: 1_690, completionID: workID))

        XCTAssertTrue(engine.extend(byMinutes: 5, at: 1_700, completionID: firstExtension.id))
        XCTAssertEqual(engine.phase, .running(deadline: 2_000))
        let secondEvents = engine.tick(at: 2_000)
        let secondExtension = try XCTUnwrap(engine.pendingCompletion)
        XCTAssertEqual(secondEvents, [.workSessionExtended(minutes: 5), .completed(secondExtension)])
        XCTAssertTrue(secondExtension.isExtension)
        XCTAssertEqual(secondExtension.totalMinutes, 33)
        XCTAssertEqual(engine.completedInCycle, 1)
        XCTAssertEqual(engine.tick(at: 2_001), [])
    }

    func testExtensionRangeIncludesOneAndOneHundredTwentyMinutes() {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        let awaiting = engine

        XCTAssertFalse(engine.extend(byMinutes: 0, at: 1_500))
        XCTAssertFalse(engine.extend(byMinutes: 121, at: 1_500))
        XCTAssertEqual(engine, awaiting)
        XCTAssertTrue(engine.extend(byMinutes: 1, at: 1_500))
        XCTAssertEqual(engine.phase, .running(deadline: 1_560))

        _ = engine.tick(at: 1_560)
        XCTAssertTrue(engine.extend(byMinutes: 120, at: 1_560))
        XCTAssertEqual(engine.phase, .running(deadline: 8_760))
    }

    func testBreakExtensionEmitsOnlyCompletion() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        XCTAssertTrue(engine.takeBreak(at: 1_500))
        _ = engine.tick(at: 1_800)
        let breakID = try XCTUnwrap(engine.pendingCompletion?.id)
        XCTAssertTrue(engine.extend(byMinutes: 3, at: 1_800, completionID: breakID))

        let events = engine.tick(at: 1_980)
        let completion = try XCTUnwrap(engine.pendingCompletion)
        XCTAssertEqual(events, [.completed(completion)])
        XCTAssertEqual(completion.sessionType, .shortBreak)
        XCTAssertEqual(completion.nextSessionType, .work)
        XCTAssertTrue(completion.isExtension)
        XCTAssertEqual(completion.totalMinutes, 8)
        XCTAssertEqual(engine.completedInCycle, 1)
    }

    func testLongBreakFollowsNthCompletionAcrossCyclesWhenTakingOrSkippingBreaks() throws {
        for sessionsBeforeLongBreak in 1...8 {
            let cycleDurations = TimerDurations(
                workMinutes: 1, shortBreakMinutes: 2, longBreakMinutes: 3,
                sessionsBeforeLongBreak: sessionsBeforeLongBreak
            )
            for takingBreaks in [true, false] {
                var engine = PomodoroTimerEngine(durations: cycleDurations)
                var now: TimeInterval = 0
                engine.start(at: now)

                for cycle in 1...2 {
                    for session in 1...sessionsBeforeLongBreak {
                        let context = "N=\(sessionsBeforeLongBreak), cycle \(cycle), session \(session), taking breaks: \(takingBreaks)"
                        let isLast = session == sessionsBeforeLongBreak
                        let expectedBreak: SessionType = isLast ? .longBreak : .shortBreak
                        now += 60
                        let events = engine.tick(at: now)
                        let completion = try XCTUnwrap(engine.pendingCompletion, context)
                        XCTAssertEqual(events, [.workSessionRecorded(minutes: 1), .completed(completion)], context)
                        XCTAssertEqual(completion.nextSessionType, expectedBreak, context)
                        XCTAssertEqual(engine.completedInCycle, session, context)

                        if takingBreaks {
                            XCTAssertTrue(engine.takeBreak(at: now, completionID: completion.id), context)
                            let breakDeadline = now + (isLast ? 180 : 120)
                            XCTAssertEqual(engine.sessionType, expectedBreak, context)
                            XCTAssertEqual(engine.phase, .running(deadline: breakDeadline), context)
                            XCTAssertEqual(engine.completedInCycle, isLast ? 0 : session, context)
                            now = breakDeadline
                            _ = engine.tick(at: now)
                            XCTAssertTrue(engine.startWork(at: now), context)
                        } else {
                            XCTAssertTrue(engine.skipBreak(at: now, completionID: completion.id), context)
                        }

                        XCTAssertEqual(engine.sessionType, .work, context)
                        XCTAssertEqual(engine.phase, .running(deadline: now + 60), context)
                        XCTAssertEqual(engine.completedInCycle, isLast ? 0 : session, context)
                    }
                }
            }
        }
    }

    func testAutoAdvanceStartsLongBreakOnNthCompletionAcrossCycles() throws {
        for sessionsBeforeLongBreak in 1...8 {
            let cycleDurations = TimerDurations(
                workMinutes: 1, shortBreakMinutes: 2, longBreakMinutes: 3,
                sessionsBeforeLongBreak: sessionsBeforeLongBreak
            )
            var engine = PomodoroTimerEngine(durations: cycleDurations, autoAdvance: true)
            var now: TimeInterval = 0
            engine.start(at: now)

            for cycle in 1...2 {
                for session in 1...sessionsBeforeLongBreak {
                    let context = "N=\(sessionsBeforeLongBreak), cycle \(cycle), session \(session)"
                    let isLast = session == sessionsBeforeLongBreak
                    let expectedBreak: SessionType = isLast ? .longBreak : .shortBreak
                    now += 60
                    let events = engine.tick(at: now)
                    guard case .completed(let completion) = try XCTUnwrap(events.last, context) else {
                        return XCTFail("Expected a completion event for \(context)")
                    }

                    XCTAssertEqual(completion.nextSessionType, expectedBreak, context)
                    XCTAssertTrue(completion.autoAdvanced, context)
                    XCTAssertEqual(engine.sessionType, expectedBreak, context)
                    XCTAssertEqual(engine.completedInCycle, isLast ? 0 : session, context)
                    XCTAssertNil(engine.pendingCompletion, context)
                    now += isLast ? 180 : 120
                    XCTAssertEqual(engine.phase, .running(deadline: now), context)
                    _ = engine.tick(at: now)
                    XCTAssertEqual(engine.sessionType, .work, context)
                    XCTAssertEqual(engine.phase, .running(deadline: now + 60), context)
                    XCTAssertEqual(engine.completedInCycle, isLast ? 0 : session, context)
                }
            }
        }
    }

    func testFourthCompletedWorkSessionKeepsLongBreakThroughExtension() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        for session in 1...4 {
            let deadline = TimeInterval(session * 1_500)
            _ = engine.tick(at: deadline)
            let completion = try XCTUnwrap(engine.pendingCompletion)
            XCTAssertEqual(engine.completedInCycle, session)
            XCTAssertEqual(completion.nextSessionType, session == 4 ? .longBreak : .shortBreak)
            if session < 4 {
                XCTAssertTrue(engine.skipBreak(at: deadline, completionID: completion.id))
            }
        }

        XCTAssertTrue(engine.extend(byMinutes: 3, at: 6_000))
        XCTAssertEqual(engine.completedInCycle, 4)
        XCTAssertEqual(engine.nextSessionType, .longBreak)
        let events = engine.tick(at: 6_180)
        let completion = try XCTUnwrap(engine.pendingCompletion)
        XCTAssertEqual(events, [.workSessionExtended(minutes: 3), .completed(completion)])
        XCTAssertEqual(completion.nextSessionType, .longBreak)
        XCTAssertEqual(engine.completedInCycle, 4)
        XCTAssertTrue(engine.takeBreak(at: 6_180, completionID: completion.id))
        XCTAssertEqual(engine.sessionType, .longBreak)
        XCTAssertEqual(engine.phase, .running(deadline: 7_080))
        XCTAssertEqual(engine.completedInCycle, 0)

        _ = engine.tick(at: 7_080)
        XCTAssertTrue(engine.startWork(at: 7_080))
        _ = engine.tick(at: 8_580)
        XCTAssertEqual(engine.completedInCycle, 1)
        XCTAssertEqual(engine.pendingCompletion?.nextSessionType, .shortBreak)
    }

    func testMidWorkSkipLoadsShortBreakWithoutCountingTowardLongBreak() {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 3)
        engine.start(at: 0)
        engine.skip(at: 600)
        XCTAssertEqual(engine.sessionType, .shortBreak)
        XCTAssertEqual(engine.phase, .ready)
        XCTAssertEqual(engine.remaining(at: 600), 300)
        XCTAssertEqual(engine.completedInCycle, 3)
        XCTAssertNil(engine.pendingCompletion)

        engine.start(at: 600)
        engine.skip(at: 650)
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.phase, .running(deadline: 2_150))
        XCTAssertEqual(engine.completedInCycle, 3)
        _ = engine.tick(at: 2_150)
        XCTAssertEqual(engine.completedInCycle, 4)
        XCTAssertEqual(engine.pendingCompletion?.nextSessionType, .longBreak)
    }

    func testSeededCompletedWorkCountSchedulesLongBreakOnNextCompletion() {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 3)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        XCTAssertEqual(engine.pendingCompletion?.nextSessionType, .longBreak)
        XCTAssertEqual(engine.completedInCycle, 4)
    }

    func testLoweringLongBreakThresholdBelowCycleCountSchedulesLongBreakOnNextCompletion() {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 3)
        engine.start(at: 0)
        engine.updateDurations(TimerDurations(
            workMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsBeforeLongBreak: 2
        ))

        XCTAssertEqual(engine.completedInCycle, 3)
        XCTAssertEqual(engine.cycleProgress, 2)
        XCTAssertEqual(engine.phase, .running(deadline: 1_500))
        _ = engine.tick(at: 1_500)
        XCTAssertEqual(engine.completedInCycle, 4)
        XCTAssertEqual(engine.pendingCompletion?.nextSessionType, .longBreak)
    }

    func testResetCycleKeepsCurrentWorkAndSchedulesLongBreakAfterNNewCompletions() {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 2)
        engine.start(at: 100)
        engine.resetCycle()

        XCTAssertEqual(engine.completedInCycle, 0)
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.phase, .running(deadline: 1_600))
        XCTAssertEqual(engine.remaining(at: 200), 1_400)
        for session in 1...4 {
            let deadline = TimeInterval(100 + session * 1_500)
            _ = engine.tick(at: deadline)
            XCTAssertEqual(engine.completedInCycle, session)
            XCTAssertEqual(engine.pendingCompletion?.nextSessionType, session == 4 ? .longBreak : .shortBreak)
            if session < 4 {
                XCTAssertTrue(engine.skipBreak(at: deadline))
            }
        }
    }

    func testCycleProgressStaysFullDuringLongBreakIncludingAfterReset() {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 2)
        engine.start(at: 0)
        XCTAssertEqual(engine.cycleProgress, 2)

        _ = engine.tick(at: 1_500)
        XCTAssertEqual(engine.cycleProgress, 3)
        XCTAssertTrue(engine.takeBreak(at: 1_500))
        XCTAssertEqual(engine.sessionType, .shortBreak)
        XCTAssertEqual(engine.cycleProgress, 3)
        _ = engine.tick(at: 1_800)
        XCTAssertTrue(engine.startWork(at: 1_800))
        XCTAssertEqual(engine.cycleProgress, 3)

        _ = engine.tick(at: 3_300)
        XCTAssertEqual(engine.cycleProgress, 4)
        XCTAssertTrue(engine.takeBreak(at: 3_300))
        XCTAssertEqual(engine.sessionType, .longBreak)
        XCTAssertEqual(engine.completedInCycle, 0)
        XCTAssertEqual(engine.cycleProgress, 4)

        engine.reset()
        XCTAssertEqual(engine.phase, .ready)
        XCTAssertEqual(engine.sessionType, .longBreak)
        XCTAssertEqual(engine.remaining(at: 3_400), 900)
        XCTAssertEqual(engine.completedInCycle, 0)
        XCTAssertEqual(engine.cycleProgress, 4)

        engine.start(at: 3_400)
        _ = engine.tick(at: 4_300)
        XCTAssertTrue(engine.startWork(at: 4_300))
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.cycleProgress, 0)
    }

    func testSkipAtZeroStartsWorkAfterEitherWorkOrBreak() {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)

        engine.skip(at: 1_510)
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.phase, .running(deadline: 3_010))
        XCTAssertNil(engine.pendingCompletion)

        _ = engine.tick(at: 3_010)
        XCTAssertTrue(engine.takeBreak(at: 3_010))
        _ = engine.tick(at: 3_310)
        engine.skip(at: 3_320)
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.phase, .running(deadline: 4_820))
        XCTAssertNil(engine.pendingCompletion)
    }

    func testAutoAdvanceStartsNextSessionAtTickTimeWithoutPendingCompletion() throws {
        var engine = PomodoroTimerEngine(durations: durations, autoAdvance: true)
        engine.start(at: 0)

        let events = engine.tick(at: 10_000)
        let lastEvent = try XCTUnwrap(events.last)
        guard case .completed(let completion) = lastEvent else {
            return XCTFail("Expected a completion event, got \(lastEvent)")
        }
        XCTAssertEqual(events, [.workSessionRecorded(minutes: 25), .completed(completion)])
        XCTAssertTrue(completion.autoAdvanced)
        XCTAssertEqual(completion.nextSessionType, .shortBreak)
        XCTAssertEqual(engine.sessionType, .shortBreak)
        XCTAssertEqual(engine.phase, .running(deadline: 10_300))
        XCTAssertNil(engine.pendingCompletion)
        XCTAssertEqual(engine.tick(at: 10_000), [])
    }

    func testResetClearsPendingCompletionAndExtension() {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        XCTAssertTrue(engine.extend(byMinutes: 3, at: 1_500))
        _ = engine.tick(at: 1_680)
        XCTAssertNotNil(engine.pendingCompletion)
        XCTAssertEqual(engine.extensionDuration, 180)

        engine.reset()
        XCTAssertEqual(engine.phase, .ready)
        XCTAssertEqual(engine.sessionType, .work)
        XCTAssertEqual(engine.remaining(at: 2_000), 1_500)
        XCTAssertEqual(engine.totalDuration, 1_500)
        XCTAssertEqual(engine.extensionDuration, 0)
        XCTAssertNil(engine.pendingCompletion)
        XCTAssertEqual(engine.tick(at: 2_000), [])
    }

    func testUpdateDurationsReloadsReadySession() {
        var engine = PomodoroTimerEngine(durations: durations)
        let updated = TimerDurations(
            workMinutes: 40, shortBreakMinutes: 7, longBreakMinutes: 20, sessionsBeforeLongBreak: 3
        )

        engine.updateDurations(updated)
        XCTAssertEqual(engine.durations, updated)
        XCTAssertEqual(engine.remaining(at: 0), 2_400)
        engine.start(at: 0)
        XCTAssertEqual(engine.phase, .running(deadline: 2_400))
    }

    /// Mid-session changes are stored but only take effect from the next session.
    func testUpdateDurationsDoesNotAlterActiveSession() {
        var engine = PomodoroTimerEngine(durations: durations)
        let updated = TimerDurations(
            workMinutes: 40, shortBreakMinutes: 7, longBreakMinutes: 20, sessionsBeforeLongBreak: 3
        )
        engine.start(at: 0)
        let running = engine
        engine.pause(at: 100)
        let paused = engine
        engine.start(at: 100)
        _ = engine.tick(at: 1_500)

        for original in [running, paused, engine] {
            var active = original
            active.updateDurations(updated)
            XCTAssertEqual(active.phase, original.phase)
            XCTAssertEqual(active.plannedDuration, original.plannedDuration)
            XCTAssertEqual(active.durations, updated, "Durations not stored in \(original.phase)")
        }

        // The pending break and the work session after it use the new lengths.
        var awaiting = engine
        awaiting.updateDurations(updated)
        XCTAssertTrue(awaiting.takeBreak(at: 1_500))
        XCTAssertEqual(awaiting.plannedDuration, 420)
        _ = awaiting.tick(at: 1_920)
        XCTAssertTrue(awaiting.startWork(at: 1_920))
        XCTAssertEqual(awaiting.plannedDuration, 2_400)
    }

    func testReadySnapshotRestoresWithUpdatedDurations() throws {
        let engine = PomodoroTimerEngine(durations: durations)
        let saved = try roundTrip(engine.snapshot(monotonicNow: 100, wallNow: Date(timeIntervalSince1970: 1_000)))
        XCTAssertEqual(saved.phase, .ready)
        let updated = TimerDurations(
            workMinutes: 40, shortBreakMinutes: 7, longBreakMinutes: 20, sessionsBeforeLongBreak: 3
        )

        var restored = try XCTUnwrap(PomodoroTimerEngine(
            restoring: saved, durations: updated, autoAdvance: true,
            monotonicNow: 5, wallNow: Date(timeIntervalSince1970: 2_000)
        ))
        XCTAssertEqual(restored.phase, .ready)
        XCTAssertEqual(restored.durations, updated)
        XCTAssertTrue(restored.autoAdvance)
        XCTAssertEqual(restored.remaining(at: 5), 2_400)
        restored.start(at: 5)
        XCTAssertEqual(restored.phase, .running(deadline: 2_405))
    }

    func testRunningSnapshotMapsDeadlineThroughWallClockOnRestore() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 100)
        let saved = try roundTrip(engine.snapshot(monotonicNow: 100, wallNow: Date(timeIntervalSince1970: 1_000)))
        XCTAssertEqual(saved.phase, .running(endsAt: Date(timeIntervalSince1970: 2_500)))

        let restored = try XCTUnwrap(PomodoroTimerEngine(
            restoring: saved, durations: durations, autoAdvance: false,
            monotonicNow: 5, wallNow: Date(timeIntervalSince1970: 2_000)
        ))
        XCTAssertEqual(restored.phase, .running(deadline: 505))
        XCTAssertEqual(restored.remaining(at: 5), 500)
        XCTAssertNil(restored.pendingCompletion)
    }

    func testRunningSnapshotExpiredWhileClosedCompletesExactlyOnceOnNextTick() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 100)
        let saved = try roundTrip(engine.snapshot(monotonicNow: 100, wallNow: Date(timeIntervalSince1970: 1_000)))

        var restored = try XCTUnwrap(PomodoroTimerEngine(
            restoring: saved, durations: durations, autoAdvance: false,
            monotonicNow: 5, wallNow: Date(timeIntervalSince1970: 2_600)
        ))
        XCTAssertTrue(restored.isRunning)
        XCTAssertEqual(restored.remaining(at: 5), 0)
        XCTAssertEqual(restored.completedInCycle, 0)
        XCTAssertNil(restored.pendingCompletion)

        let events = restored.tick(at: 5)
        let completion = try XCTUnwrap(restored.pendingCompletion)
        XCTAssertEqual(events, [.workSessionRecorded(minutes: 25), .completed(completion)])
        XCTAssertFalse(completion.isExtension)
        XCTAssertEqual(restored.phase, .awaitingDecision)
        XCTAssertEqual(restored.tick(at: 5), [])
        XCTAssertEqual(restored.tick(at: 50), [])
        XCTAssertEqual(restored.completedInCycle, 1)
    }

    func testPausedSnapshotKeepsRemainingTimeWhenDurationsChange() throws {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 100)
        engine.pause(at: 200.25)
        let saved = try roundTrip(engine.snapshot(monotonicNow: 250, wallNow: Date(timeIntervalSince1970: 1_000)))
        XCTAssertEqual(saved.phase, .paused(remaining: 1_399.75))
        let updated = TimerDurations(
            workMinutes: 10, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsBeforeLongBreak: 4
        )

        var restored = try XCTUnwrap(PomodoroTimerEngine(
            restoring: saved, durations: updated, autoAdvance: false,
            monotonicNow: 5, wallNow: Date(timeIntervalSince1970: 4_000)
        ))
        XCTAssertEqual(restored.phase, .paused(remaining: 1_399.75))
        XCTAssertEqual(restored.plannedDuration, 1_500)
        XCTAssertEqual(restored.remaining(at: 5), 1_399.75)
        XCTAssertEqual(restored.tick(at: 5), [])
        restored.start(at: 5)
        XCTAssertEqual(restored.phase, .running(deadline: 1_404.75))
    }

    func testAwaitingDecisionSnapshotPreservesPendingCompletionAndScheduledLongBreak() throws {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 2)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        XCTAssertTrue(engine.skipBreak(at: 1_500))
        _ = engine.tick(at: 3_000)
        let pending = try XCTUnwrap(engine.pendingCompletion)
        let saved = try roundTrip(engine.snapshot(monotonicNow: 3_000, wallNow: Date(timeIntervalSince1970: 1_000)))
        XCTAssertEqual(saved.phase, .awaitingDecision)

        var restored = try XCTUnwrap(PomodoroTimerEngine(
            restoring: saved, durations: durations, autoAdvance: false,
            monotonicNow: 5, wallNow: Date(timeIntervalSince1970: 2_000)
        ))
        XCTAssertEqual(restored.phase, .awaitingDecision)
        XCTAssertEqual(restored.pendingCompletion, pending)
        XCTAssertEqual(restored.completedInCycle, 4)
        XCTAssertEqual(restored.nextSessionType, .longBreak)
        XCTAssertEqual(restored.tick(at: 5), [])
        XCTAssertTrue(restored.takeBreak(at: 5, completionID: pending.id))
        XCTAssertEqual(restored.sessionType, .longBreak)
        XCTAssertEqual(restored.completedInCycle, 0)
        XCTAssertEqual(restored.phase, .running(deadline: 905))
        _ = restored.tick(at: 905)
        let nextPending = try XCTUnwrap(restored.pendingCompletion)
        XCTAssertGreaterThan(nextPending.id, pending.id)
    }

    func testRunningExtensionSnapshotOnlyRecordsExtensionMinutesAfterRestore() throws {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: 3)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        XCTAssertTrue(engine.extend(byMinutes: 3, at: 1_500))
        let saved = try roundTrip(engine.snapshot(monotonicNow: 1_530, wallNow: Date(timeIntervalSince1970: 1_000)))
        XCTAssertEqual(saved.phase, .running(endsAt: Date(timeIntervalSince1970: 1_150)))

        var restored = try XCTUnwrap(PomodoroTimerEngine(
            restoring: saved, durations: durations, autoAdvance: false,
            monotonicNow: 5, wallNow: Date(timeIntervalSince1970: 1_050)
        ))
        XCTAssertEqual(restored.phase, .running(deadline: 105))
        XCTAssertEqual(restored.remaining(at: 5), 100)
        XCTAssertEqual(restored.extensionDuration, 180)
        XCTAssertEqual(restored.completedInCycle, 4)
        XCTAssertEqual(restored.nextSessionType, .longBreak)
        XCTAssertNil(restored.pendingCompletion)
        XCTAssertEqual(restored.tick(at: 104), [])

        let events = restored.tick(at: 105)
        let completion = try XCTUnwrap(restored.pendingCompletion)
        XCTAssertEqual(events, [.workSessionExtended(minutes: 3), .completed(completion)])
        XCTAssertTrue(completion.isExtension)
        XCTAssertEqual(completion.totalMinutes, 28)
        XCTAssertEqual(completion.nextSessionType, .longBreak)
        XCTAssertEqual(restored.completedInCycle, 4)
    }

    func testRestoreRejectsInvalidSnapshots() {
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        let wallNow = Date(timeIntervalSince1970: 1_000)
        let valid = engine.snapshot(monotonicNow: 1_500, wallNow: wallNow)
        XCTAssertEqual(valid.version, 1)

        var wrongVersion = valid
        wrongVersion.version = 2
        var missingCompletion = valid
        missingCompletion.pendingCompletion = nil
        var zeroDuration = valid
        zeroDuration.plannedDuration = 0
        var negativeDuration = valid
        negativeDuration.plannedDuration = -1

        let cases = [
            ("unsupported version", wrongVersion),
            ("missing pending completion", missingCompletion),
            ("zero planned duration", zeroDuration),
            ("negative planned duration", negativeDuration)
        ]
        for (description, snapshot) in cases {
            XCTAssertNil(PomodoroTimerEngine(
                restoring: snapshot, durations: durations, autoAdvance: false, monotonicNow: 5, wallNow: wallNow
            ), description)
        }
    }

    private func roundTrip(
        _ snapshot: EngineSnapshot, file: StaticString = #filePath, line: UInt = #line
    ) throws -> EngineSnapshot {
        let savedSession = SavedSession(engine: snapshot, statsEntryID: nil)
        let data = try JSONEncoder().encode(savedSession)
        let decoded = try JSONDecoder().decode(SavedSession.self, from: data)
        XCTAssertEqual(decoded, savedSession, file: file, line: line)
        return decoded.engine
    }

    private func assertDecisionActionsRejected(
        _ original: PomodoroTimerEngine, at now: TimeInterval, file: StaticString = #filePath, line: UInt = #line
    ) {
        var engine = original
        XCTAssertFalse(engine.takeBreak(at: now), file: file, line: line)
        XCTAssertFalse(engine.skipBreak(at: now), file: file, line: line)
        XCTAssertFalse(engine.startWork(at: now), file: file, line: line)
        XCTAssertFalse(engine.extend(byMinutes: 3, at: now), file: file, line: line)
        XCTAssertEqual(engine, original, file: file, line: line)
    }
}
