import CoreAudio
import XCTest
import PomodoroCore
@testable import Pomodoro

final class AlarmTests: XCTestCase {
    private var h: TestHarness!
    private var vm: TimerViewModel!

    override func setUp() {
        h = TestHarness()
        vm = h.makeViewModel()
        vm.workDuration = 1
        vm.shortBreakDuration = 1
        vm.workAlarm = AlarmSettings(sound: BuiltInSound.warmSuccess.alarmSound, volume: 0.05)
        vm.breakAlarm = AlarmSettings(sound: BuiltInSound.crystalPing.alarmSound, volume: 0.05)
        vm.repeatAlarmUntilAcknowledged = true
    }

    override func tearDown() {
        vm.silenceAlarm()
        vm = nil
        h.tearDown()
    }

    func testPreviewOfEveryBuiltInSoundAndSilentDoesNotRepeatOrChangeSettings() {
        let workAlarm = vm.workAlarm
        let breakAlarm = vm.breakAlarm
        XCTAssertEqual(BuiltInSound.all.count, 4)
        for sound in BuiltInSound.all {
            XCTAssertNotNil(vm.soundLibrary.url(for: sound.alarmSound), sound.title)
            vm.previewAlarm(AlarmSettings(sound: sound.alarmSound, volume: 0.05))
            XCTAssertFalse(vm.isAlarmRepeating, sound.title)
        }
        vm.previewAlarm(AlarmSettings(sound: .silent, volume: 0.05))
        XCTAssertFalse(vm.isAlarmRepeating)
        XCTAssertNil(vm.pendingCompletion)
        XCTAssertEqual(vm.workAlarm, workAlarm)
        XCTAssertEqual(vm.breakAlarm, breakAlarm)
    }

    func testSilencingStopsRepetitionWithoutAcknowledgingCompletion() throws {
        vm.start()
        let completion = try finishRepeatingSession(.work)

        vm.silenceAlarm()

        XCTAssertFalse(vm.isAlarmRepeating)
        XCTAssertEqual(vm.pendingCompletion, completion)
        XCTAssertEqual(vm.timeRemaining, 0)
        XCTAssertFalse(vm.isRunning)
    }

    func testTakingBreakAndStartingWorkAcknowledgeTheirAlarms() throws {
        vm.start()
        let work = try finishRepeatingSession(.work)
        vm.takeBreak(work.id)
        assertAcknowledged()

        let shortBreak = try finishRepeatingSession(.shortBreak)
        vm.startWork(shortBreak.id)
        assertAcknowledged()
    }

    func testExtendingWorkAndSkippingBreakAcknowledgeTheirAlarms() throws {
        vm.start()
        let work = try finishRepeatingSession(.work)
        vm.extend(work.id, minutes: 1)
        assertAcknowledged()

        let extensionCompletion = try finishRepeatingSession(.work)
        vm.skipBreak(extensionCompletion.id)
        assertAcknowledged()
    }

    func testTurningRepeatOffStopsTheCurrentAlarmWithoutAcknowledgingCompletion() throws {
        vm.start()
        let work = try finishRepeatingSession(.work)

        vm.repeatAlarmUntilAcknowledged = false

        XCTAssertFalse(vm.isAlarmRepeating)
        XCTAssertEqual(vm.pendingCompletion, work)
    }

    func testDismissingThePanelStopsTheAlarmAndKeepsTheDecisionPending() throws {
        vm.start()
        let work = try finishRepeatingSession(.work)

        vm.dismissCompletionPanel(work.id)

        XCTAssertFalse(vm.isAlarmRepeating)
        XCTAssertEqual(vm.dismissedCompletionID, work.id)
        XCTAssertEqual(vm.pendingCompletion, work)
        XCTAssertEqual(vm.timeRemaining, 0)
        XCTAssertFalse(vm.isRunning)

        // It stays quiet while waiting, and a later decision still works.
        finishMinute()
        XCTAssertFalse(vm.isAlarmRepeating)
        vm.takeBreak(work.id)
        let shortBreak = try finishRepeatingSession(.shortBreak)
        vm.dismissCompletionPanel(shortBreak.id)
        XCTAssertFalse(vm.isAlarmRepeating)
        XCTAssertEqual(vm.pendingCompletion, shortBreak)
    }

    func testRelaunchKeepsDismissedCompletionSilent() throws {
        vm.start()
        let work = try finishRepeatingSession(.work)
        vm.dismissCompletionPanel(work.id)

        vm = h.makeViewModel()
        vm.refresh()

        XCTAssertEqual(vm.dismissedCompletionID, work.id)
        XCTAssertFalse(vm.isAlarmRepeating)
        XCTAssertEqual(vm.pendingCompletion, work)
    }

    func testAutoAdvancedWorkAndBreakCompletionsNeverRepeat() throws {
        try requireAudioOutput()
        vm.autoAdvance = true
        vm.start()
        let nextSessions: [SessionType] = [.shortBreak, .work]
        for next in nextSessions {
            finishMinute()
            XCTAssertEqual(vm.sessionType, next)
            XCTAssertTrue(vm.isRunning)
            XCTAssertNil(vm.pendingCompletion)
            XCTAssertFalse(vm.isAlarmRepeating)
        }
    }

    func testSilentWorkDoesNotRepeatAndUsesDifferentSettingsFromBreak() throws {
        vm.workAlarm = AlarmSettings(sound: .silent, volume: 0.05)
        vm.start()
        finishMinute()
        let work = try XCTUnwrap(vm.pendingCompletion)
        XCTAssertFalse(vm.isAlarmRepeating)

        vm.takeBreak(work.id)
        _ = try finishRepeatingSession(.shortBreak)
    }

    func testZeroVolumeBuiltInAlarmDoesNotRepeat() {
        vm.workAlarm.volume = 0
        vm.start()
        finishMinute()

        XCTAssertNotNil(vm.pendingCompletion)
        XCTAssertFalse(vm.isAlarmRepeating)
    }

    func testWorkAndBreakSoundsAndVolumesPersistIndependently() {
        let work = AlarmSettings(sound: BuiltInSound.gameOver.alarmSound, volume: 0.25)
        let shortBreak = AlarmSettings(sound: BuiltInSound.levelComplete.alarmSound, volume: 0.65)
        vm.workAlarm = work
        XCTAssertEqual(vm.breakAlarm, AlarmSettings(sound: BuiltInSound.crystalPing.alarmSound, volume: 0.05))
        vm.breakAlarm = shortBreak
        XCTAssertEqual(vm.workAlarm, work)

        vm = h.makeViewModel()
        XCTAssertEqual(vm.workAlarm, work)
        XCTAssertEqual(vm.breakAlarm, shortBreak)

        vm.workAlarm.volume = 0.4
        vm.breakAlarm.sound = .silent
        vm = h.makeViewModel()
        XCTAssertEqual(vm.workAlarm, AlarmSettings(sound: work.sound, volume: 0.4))
        XCTAssertEqual(vm.breakAlarm, AlarmSettings(sound: .silent, volume: shortBreak.volume))
    }

    private func finishMinute() {
        h.clock.advance(60)
        vm.refresh()
    }

    private func finishRepeatingSession(_ type: SessionType, file: StaticString = #filePath, line: UInt = #line) throws -> SessionCompletion {
        try requireAudioOutput()
        XCTAssertTrue(vm.isRunning, file: file, line: line)
        finishMinute()
        let completion = try XCTUnwrap(vm.pendingCompletion, file: file, line: line)
        XCTAssertEqual(completion.sessionType, type, file: file, line: line)
        XCTAssertTrue(vm.isAlarmRepeating, file: file, line: line)
        return completion
    }

    private func assertAcknowledged(file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(vm.isRunning, file: file, line: line)
        XCTAssertNil(vm.pendingCompletion, file: file, line: line)
        XCTAssertFalse(vm.isAlarmRepeating, file: file, line: line)
    }

    private func requireAudioOutput() throws {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        // AlarmPlayer only enables repetition after AVAudioPlayer successfully starts.
        if status != noErr || device == kAudioObjectUnknown {
            throw XCTSkip("Core Audio has no accessible default output device (status \(status)).")
        }
    }
}
