import CoreGraphics
import XCTest
@testable import PomodoroCore

final class CompletionPanelModelTests: XCTestCase {
    private let durations = TimerDurations(
        workMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsBeforeLongBreak: 4
    )

    func testWorkCompletionShowsTakeBreakAndSkipBreakAndIncludesTaskLabel() throws {
        let engine = completeWork()
        let completion = try XCTUnwrap(engine.pendingCompletion)
        let model = CompletionPanelModel(completion: completion, durations: durations, taskLabel: "Read chapter")

        XCTAssertEqual(model.completionID, completion.id)
        XCTAssertEqual(model.sessionType, .work)
        XCTAssertEqual(model.title, "Focus session complete")
        XCTAssertEqual(model.primaryTitle, "Take Break")
        XCTAssertEqual(model.primaryAction, .takeBreak)
        XCTAssertEqual(model.secondaryTitle, "Skip Break")
        XCTAssertEqual(model.secondaryAction, .skipBreak)
        XCTAssertTrue(model.message.contains("Read chapter"))
    }

    func testWorkCompletionWithLongBreakShowsTakeLongBreak() throws {
        let engine = completeWork(completedInCycle: 3)
        let completion = try XCTUnwrap(engine.pendingCompletion)
        let model = CompletionPanelModel(completion: completion, durations: durations)

        XCTAssertEqual(model.title, "Focus session complete")
        XCTAssertEqual(model.primaryTitle, "Take Long Break")
        XCTAssertEqual(model.primaryAction, .takeBreak)
        XCTAssertEqual(model.secondaryTitle, "Skip Break")
        XCTAssertEqual(model.secondaryAction, .skipBreak)
    }

    func testExtendedWorkCompletionShowsExtendedFocusTitle() throws {
        var engine = completeWork()
        XCTAssertTrue(engine.extend(byMinutes: 3, at: 1_500))
        _ = engine.tick(at: 1_680)
        let completion = try XCTUnwrap(engine.pendingCompletion)
        let model = CompletionPanelModel(completion: completion, durations: durations)

        XCTAssertEqual(model.title, "Extended focus complete")
        XCTAssertEqual(model.primaryAction, .takeBreak)
        XCTAssertEqual(model.secondaryAction, .skipBreak)
    }

    func testBreakCompletionsShowStartWorkWithoutSecondaryAction() throws {
        let cases: [(SessionType, Int, TimeInterval, String)] = [
            (.shortBreak, 0, 1_800, "Short break over"),
            (.longBreak, 3, 2_400, "Long break over")
        ]
        for (sessionType, completedInCycle, deadline, title) in cases {
            var engine = completeWork(completedInCycle: completedInCycle)
            XCTAssertTrue(engine.takeBreak(at: 1_500))
            _ = engine.tick(at: deadline)
            let completion = try XCTUnwrap(engine.pendingCompletion)
            let model = CompletionPanelModel(completion: completion, durations: durations)

            XCTAssertEqual(model.sessionType, sessionType)
            XCTAssertEqual(model.title, title)
            XCTAssertEqual(model.primaryTitle, "Start Work")
            XCTAssertEqual(model.primaryAction, .startWork)
            XCTAssertNil(model.secondaryTitle)
            XCTAssertNil(model.secondaryAction)
        }
    }

    func testParseCustomMinutesAcceptsWholeNumbersInRange() {
        XCTAssertEqual(CompletionPanelModel.parseCustomMinutes("7"), 7)
        XCTAssertEqual(CompletionPanelModel.parseCustomMinutes(" 10 "), 10)
        XCTAssertEqual(CompletionPanelModel.parseCustomMinutes("1"), 1)
        XCTAssertEqual(CompletionPanelModel.parseCustomMinutes("120"), 120)
        for input in ["0", "121", "abc", "", "2.5"] {
            XCTAssertNil(CompletionPanelModel.parseCustomMinutes(input), "Invalid input: \(input.debugDescription)")
        }
    }

    func testPanelOriginCentersNearTopOfVisibleFrameWithMargin() {
        let frame = CGRect(x: -1_000, y: 100, width: 1_000, height: 800)
        let size = CGSize(width: 400, height: 120)

        XCTAssertEqual(PanelPlacement.origin(for: size, in: frame, topMargin: 20), CGPoint(x: -700, y: 760))
    }

    func testPanelOriginClampsToVisibleFrameWhenPanelIsTooLarge() {
        let frame = CGRect(x: -1_000, y: 100, width: 1_000, height: 800)
        let size = CGSize(width: 1_100, height: 900)

        XCTAssertEqual(PanelPlacement.origin(for: size, in: frame), CGPoint(x: -1_000, y: 100))
    }

    func testScreenIndexSelectsContainingScreenOrFallsBackToFirst() {
        let frames = [
            CGRect(x: 0, y: 0, width: 1_000, height: 800),
            CGRect(x: -800, y: 0, width: 800, height: 600)
        ]

        XCTAssertEqual(PanelPlacement.screenIndex(containing: CGPoint(x: -500, y: 300), screenFrames: frames), 1)
        XCTAssertEqual(PanelPlacement.screenIndex(containing: CGPoint(x: 1_500, y: 300), screenFrames: frames), 0)
        XCTAssertNil(PanelPlacement.screenIndex(containing: .zero, screenFrames: []))
    }

    func testPanelDisplayDefaultsToPrimaryAndRoundTripsRawValues() {
        XCTAssertEqual(PanelDisplay.default, .primary)
        for (display, rawValue) in [(PanelDisplay.primary, "primary"), (.active, "active")] {
            XCTAssertEqual(display.rawValue, rawValue)
            XCTAssertEqual(PanelDisplay(rawValue: rawValue), display)
        }
    }

    func testPanelDisplaySelectsPrimaryOrActiveScreen() {
        let frames = [
            CGRect(x: 0, y: 0, width: 1_000, height: 800),
            CGRect(x: -800, y: 0, width: 800, height: 600)
        ]
        let cases: [(CGPoint, Int)] = [
            (CGPoint(x: 500, y: 300), 0),
            (CGPoint(x: -500, y: 300), 1),
            (CGPoint(x: 1_500, y: 300), 0)
        ]

        for (mouseLocation, activeIndex) in cases {
            XCTAssertEqual(PanelPlacement.screenIndex(for: .primary, mouseLocation: mouseLocation, screenFrames: frames), 0)
            XCTAssertEqual(PanelPlacement.screenIndex(for: .active, mouseLocation: mouseLocation, screenFrames: frames), activeIndex)
        }
    }

    func testPanelDisplayReturnsNoScreenWhenScreenListIsEmpty() {
        for display in [PanelDisplay.primary, .active] {
            XCTAssertNil(PanelPlacement.screenIndex(for: display, mouseLocation: .zero, screenFrames: []))
        }
    }

    func testIdlePolicyPausesRunningWorkAtThreshold() {
        XCTAssertEqual(IdlePolicy.evaluate(
            enabled: true, sessionType: .work, isRunning: true, isPausedForIdle: false,
            idleSeconds: 59.9, thresholdSeconds: 60
        ), .none)
        XCTAssertEqual(IdlePolicy.evaluate(
            enabled: true, sessionType: .work, isRunning: true, isPausedForIdle: false,
            idleSeconds: 60, thresholdSeconds: 60
        ), .pause)
        XCTAssertEqual(IdlePolicy.evaluate(
            enabled: true, sessionType: .work, isRunning: false, isPausedForIdle: false,
            idleSeconds: 60, thresholdSeconds: 60
        ), .none)
    }

    func testIdlePolicyResumesIdlePausedWorkOnlyBelowFiveSeconds() {
        XCTAssertEqual(IdlePolicy.evaluate(
            enabled: true, sessionType: .work, isRunning: false, isPausedForIdle: true,
            idleSeconds: 4.9, thresholdSeconds: 60
        ), .resume)
        XCTAssertEqual(IdlePolicy.evaluate(
            enabled: true, sessionType: .work, isRunning: false, isPausedForIdle: true,
            idleSeconds: 5, thresholdSeconds: 60
        ), .none)
        XCTAssertEqual(IdlePolicy.evaluate(
            enabled: true, sessionType: .work, isRunning: false, isPausedForIdle: false,
            idleSeconds: 4.9, thresholdSeconds: 60
        ), .none)
    }

    func testIdlePolicyDoesNothingForBreaksOrWhenDisabled() {
        let cases: [(Bool, SessionType)] = [(true, .shortBreak), (true, .longBreak), (false, .work)]
        for (enabled, sessionType) in cases {
            XCTAssertEqual(IdlePolicy.evaluate(
                enabled: enabled, sessionType: sessionType, isRunning: true, isPausedForIdle: false,
                idleSeconds: 90, thresholdSeconds: 60
            ), .none)
            XCTAssertEqual(IdlePolicy.evaluate(
                enabled: enabled, sessionType: sessionType, isRunning: false, isPausedForIdle: true,
                idleSeconds: 1, thresholdSeconds: 60
            ), .none)
        }
    }

    private func completeWork(completedInCycle: Int = 0) -> PomodoroTimerEngine {
        var engine = PomodoroTimerEngine(durations: durations, completedInCycle: completedInCycle)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        return engine
    }
}
