import XCTest
import PomodoroCore
@testable import Pomodoro

/// Regression tests for the Settings crash: every numeric setting clamped itself by assigning to
/// itself inside its own `didSet`, which re-entered the observer until the stack overflowed.
final class NumericSettingsTests: XCTestCase {
    private var harness: TestHarness!
    private var vm: TimerViewModel!

    override func setUp() {
        harness = TestHarness()
        vm = harness.makeViewModel()
    }

    override func tearDown() {
        vm = nil
        harness.tearDown()
    }

    private struct Setting {
        let name: String
        let keyPath: ReferenceWritableKeyPath<TimerViewModel, Int>
        let range: ClosedRange<Int>
    }

    private let settings: [Setting] = [
        Setting(name: "workDuration", keyPath: \.workDuration, range: SettingLimits.workMinutes),
        Setting(name: "shortBreakDuration", keyPath: \.shortBreakDuration, range: SettingLimits.shortBreakMinutes),
        Setting(name: "longBreakDuration", keyPath: \.longBreakDuration, range: SettingLimits.longBreakMinutes),
        Setting(name: "sessionsBeforeLongBreak", keyPath: \.sessionsBeforeLongBreak, range: SettingLimits.sessionsBeforeLongBreak),
        Setting(name: "dailyGoal", keyPath: \.dailyGoal, range: SettingLimits.dailyGoal),
        Setting(name: "idlePauseThreshold", keyPath: \.idlePauseThreshold, range: SettingLimits.idleMinutes),
    ]

    func testInRangeValuesAreStoredAndPersisted() {
        for setting in settings {
            for value in [setting.range.lowerBound, setting.range.upperBound, setting.range.lowerBound + 1] {
                vm[keyPath: setting.keyPath] = value
                XCTAssertEqual(vm[keyPath: setting.keyPath], value, setting.name)
                XCTAssertEqual(harness.defaults.integer(forKey: setting.name), value, setting.name)
            }
        }
    }

    func testOutOfRangeValuesAreClampedAndPersistedClamped() {
        for setting in settings {
            for (input, expected) in [(setting.range.upperBound + 1, setting.range.upperBound),
                                      (10_000, setting.range.upperBound),
                                      (0, setting.range.lowerBound),
                                      (-5, setting.range.lowerBound),
                                      (Int.min, setting.range.lowerBound),
                                      (Int.max, setting.range.upperBound)] {
                vm[keyPath: setting.keyPath] = input
                XCTAssertEqual(vm[keyPath: setting.keyPath], expected, "\(setting.name) = \(input)")
                XCTAssertEqual(harness.defaults.integer(forKey: setting.name), expected, "\(setting.name) = \(input)")
            }
        }
    }

    func testEachChangePublishesBoundedNumberOfTimes() {
        for setting in settings {
            var publishes = 0
            let token = vm.objectWillChange.sink { publishes += 1 }
            vm[keyPath: setting.keyPath] = setting.range.upperBound + 50
            token.cancel()
            // The value, its clamped value and the timer display it feeds: a handful, never a loop.
            XCTAssertLessThanOrEqual(publishes, 6, setting.name)
        }
    }

    func testDurationChangesReachTheTimer() {
        vm.workDuration = 40
        XCTAssertEqual(vm.durations.work, 40 * 60)
        XCTAssertEqual(vm.timeRemaining, 40 * 60)
        vm.shortBreakDuration = 7
        vm.longBreakDuration = 20
        vm.sessionsBeforeLongBreak = 3
        XCTAssertEqual(vm.durations, TimerDurations(workMinutes: 40, shortBreakMinutes: 7,
                                                    longBreakMinutes: 20, sessionsBeforeLongBreak: 3))
    }

    func testSettingsSurviveRelaunch() {
        vm.workDuration = 50
        vm.shortBreakDuration = 10
        vm.longBreakDuration = 30
        vm.sessionsBeforeLongBreak = 6
        vm.dailyGoal = 12
        vm.idlePauseThreshold = 9
        let relaunched = harness.makeViewModel()
        XCTAssertEqual(relaunched.workDuration, 50)
        XCTAssertEqual(relaunched.shortBreakDuration, 10)
        XCTAssertEqual(relaunched.longBreakDuration, 30)
        XCTAssertEqual(relaunched.sessionsBeforeLongBreak, 6)
        XCTAssertEqual(relaunched.dailyGoal, 12)
        XCTAssertEqual(relaunched.idlePauseThreshold, 9)
        XCTAssertEqual(relaunched.timeRemaining, 50 * 60)
    }
}
