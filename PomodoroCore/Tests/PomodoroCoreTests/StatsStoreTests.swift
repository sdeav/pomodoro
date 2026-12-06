import Foundation
import XCTest
@testable import PomodoroCore

final class StatsStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var store: StatsStore!
    private var now = Date(timeIntervalSince1970: 1_750_000_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        defaults = try makeTestDefaults()
        store = StatsStore(defaults: defaults, now: { [unowned self] in self.now })
    }

    func testRecordSessionIncrementsTodayAndReturnsLogEntryID() throws {
        XCTAssertEqual(store.todaySessions, 0)
        XCTAssertEqual(store.todayFocusMinutes, 0)

        let id = store.recordSession(durationMinutes: 25, taskLabel: "Read chapter")

        XCTAssertEqual(store.todaySessions, 1)
        XCTAssertEqual(store.todayFocusMinutes, 25)
        XCTAssertEqual(store.sessionLog.count, 1)
        let entry = try XCTUnwrap(store.sessionLog.first)
        XCTAssertEqual(entry.id, id)
        XCTAssertEqual(entry.timestamp, now)
        XCTAssertEqual(entry.durationMinutes, 25)
        XCTAssertEqual(entry.taskLabel, "Read chapter")
    }

    func testExtendSessionIncreasesMinutesAndUpdatesExistingEntry() {
        let id = store.recordSession(durationMinutes: 25)

        store.extendSession(id: id, byMinutes: 5)

        XCTAssertEqual(store.todaySessions, 1)
        XCTAssertEqual(store.todayFocusMinutes, 30)
        XCTAssertEqual(store.sessionLog.map(\.id), [id])
        XCTAssertEqual(store.sessionLog.map(\.durationMinutes), [30])
    }

    func testExtensionAfterMidnightCountsOnOriginalDay() throws {
        let originalDay = now
        let id = store.recordSession(durationMinutes: 25)
        now = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 1, to: originalDay))

        store.extendSession(id: id, byMinutes: 5)

        XCTAssertEqual(store.todaySessions, 0)
        XCTAssertEqual(store.todayFocusMinutes, 0)
        XCTAssertEqual(store.sessionLog.map(\.timestamp), [originalDay])
        XCTAssertEqual(store.sessionLog.map(\.durationMinutes), [30])
        now = originalDay
        XCTAssertEqual(store.todaySessions, 1)
        XCTAssertEqual(store.todayFocusMinutes, 30)
    }

    func testExtendUnknownSessionAddsMinutesToToday() {
        store.extendSession(id: UUID(), byMinutes: 5)

        XCTAssertEqual(store.todayFocusMinutes, 5)
        XCTAssertEqual(store.todaySessions, 0)
        XCTAssertTrue(store.sessionLog.isEmpty)
    }

    func testDailyTotalsAndExtendedEntrySurviveReload() throws {
        let id = store.recordSession(durationMinutes: 25, taskLabel: "Write outline")
        store.extendSession(id: id, byMinutes: 3)
        let reloaded = StatsStore(defaults: defaults, now: { [now] in now })

        XCTAssertEqual(reloaded.todaySessions, 1)
        XCTAssertEqual(reloaded.todayFocusMinutes, 28)
        XCTAssertEqual(reloaded.sessionLog.count, 1)
        let entry = try XCTUnwrap(reloaded.sessionLog.first)
        XCTAssertEqual(entry.id, id)
        XCTAssertEqual(entry.timestamp, now)
        XCTAssertEqual(entry.durationMinutes, 28)
        XCTAssertEqual(entry.taskLabel, "Write outline")
    }

    func testStatsRecorderCountsExtendedWorkOnceThroughTakingBreak() {
        let durations = TimerDurations(
            workMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsBeforeLongBreak: 4
        )
        var engine = PomodoroTimerEngine(durations: durations)
        let recorder = StatsRecorder(store: store)
        let taskLabel = "Write tests"

        engine.start(at: 0)
        engine.tick(at: 1_500).forEach { recorder.handle($0, taskLabel: taskLabel) }
        XCTAssertTrue(engine.extend(byMinutes: 5, at: 1_500))
        engine.tick(at: 1_800).forEach { recorder.handle($0, taskLabel: taskLabel) }
        XCTAssertTrue(engine.extend(byMinutes: 1, at: 1_800))
        engine.tick(at: 1_860).forEach { recorder.handle($0, taskLabel: taskLabel) }
        XCTAssertTrue(engine.takeBreak(at: 1_860))
        XCTAssertEqual(engine.sessionType, .shortBreak)

        XCTAssertEqual(store.todaySessions, 1)
        XCTAssertEqual(store.todayFocusMinutes, 31)
        XCTAssertEqual(store.sessionLog.map(\.durationMinutes), [31])
        XCTAssertEqual(store.sessionLog.map(\.taskLabel), [taskLabel])
    }

    func testStatsRecorderExtendsOriginalEntryAfterRestart() throws {
        let recorder = StatsRecorder(store: store)
        recorder.handle(.workSessionRecorded(minutes: 25), taskLabel: "Write tests")
        let entryID = try XCTUnwrap(recorder.currentEntryID)

        let reloaded = StatsStore(defaults: defaults, now: { [now] in now })
        let restored = StatsRecorder(store: reloaded)
        restored.currentEntryID = entryID
        restored.handle(.workSessionExtended(minutes: 5), taskLabel: "Write tests")

        XCTAssertEqual(reloaded.todaySessions, 1)
        XCTAssertEqual(reloaded.todayFocusMinutes, 30)
        XCTAssertEqual(reloaded.sessionLog.map(\.id), [entryID])
        XCTAssertEqual(reloaded.sessionLog.map(\.durationMinutes), [30])
    }
}
