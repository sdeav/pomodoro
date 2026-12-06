import XCTest
import PomodoroCore
@testable import Pomodoro

final class PreferencesPersistenceTests: XCTestCase {
    private var h: TestHarness!

    override func setUp() {
        h = TestHarness()
    }

    override func tearDown() {
        h.tearDown()
    }

    func testBehaviorPanelAndTaskSettingsSurviveRelaunch() {
        let vm = h.makeViewModel()
        vm.autoAdvance = true
        vm.showTaskLabelInMenuBar = true
        vm.idleDetectionEnabled = false
        vm.completionPanelDisplay = .active
        vm.repeatAlarmUntilAcknowledged = true
        vm.hotkeysEnabled = false
        vm.taskLabel = "Outline the next chapter"

        let relaunched = h.makeViewModel()
        XCTAssertTrue(relaunched.autoAdvance)
        XCTAssertTrue(relaunched.showTaskLabelInMenuBar)
        XCTAssertFalse(relaunched.idleDetectionEnabled)
        XCTAssertEqual(relaunched.completionPanelDisplay, .active)
        XCTAssertTrue(relaunched.repeatAlarmUntilAcknowledged)
        XCTAssertFalse(relaunched.hotkeysEnabled)
        XCTAssertEqual(relaunched.taskLabel, "Outline the next chapter")
    }
}
