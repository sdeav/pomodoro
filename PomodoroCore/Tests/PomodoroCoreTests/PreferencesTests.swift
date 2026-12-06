import Foundation
import XCTest
@testable import PomodoroCore

final class PreferencesTests: XCTestCase {
    func testNumericInputParsesAndClampsWholeNumbers() {
        let range = 1...10
        let hugeNumber = String(repeating: "9", count: 100)
        let cases = [
            (" \t7\n ", 7),
            ("+5", 5),
            ("0", 1),
            ("-4", 1),
            ("42", 10),
            (hugeNumber, 10),
            ("+" + hugeNumber, 10)
        ]

        for (input, expected) in cases {
            XCTAssertEqual(NumericInput.parse(input, in: range), expected, input.debugDescription)
        }
    }

    func testNumericInputRejectsNonIntegers() {
        for input in ["", "abc", "5.5", "1e3", "5 min"] {
            XCTAssertNil(NumericInput.parse(input, in: 1...10), input.debugDescription)
        }
    }

    func testStoredNumericInputUsesFallbackOrClampsPositiveValues() throws {
        let defaults = try makeDefaults()
        let key = "sessions"
        let range = 2...8

        XCTAssertEqual(NumericInput.stored(key, in: defaults, range: range, fallback: 4), 4)
        for (value, expected) in [(0, 4), (-5, 4), (1, 2), (6, 6), (9, 8)] {
            defaults.set(value, forKey: key)
            XCTAssertEqual(NumericInput.stored(key, in: defaults, range: range, fallback: 4), expected, "Stored \(value)")
        }
    }

    func testLongBreakSettingAllowsOneMinute() {
        XCTAssertEqual(SettingLimits.longBreakMinutes.lowerBound, 1)
    }

    func testSavedSessionPersistsSnapshotAndStatsEntryID() throws {
        let defaults = try makeDefaults()
        let durations = TimerDurations(
            workMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsBeforeLongBreak: 4
        )
        var engine = PomodoroTimerEngine(durations: durations)
        engine.start(at: 0)
        _ = engine.tick(at: 1_500)
        let snapshot = engine.snapshot(monotonicNow: 1_500, wallNow: Date(timeIntervalSince1970: 1_000))
        let session = SavedSession(engine: snapshot, statsEntryID: UUID())

        session.save(to: defaults)

        XCTAssertNotNil(defaults.data(forKey: "v1_current_session"))
        XCTAssertEqual(SavedSession.load(from: defaults), session)
    }

    func testSavedSessionLoadReturnsNilForMissingOrGarbageData() throws {
        let defaults = try makeDefaults()
        XCTAssertNil(SavedSession.load(from: defaults))

        defaults.set(Data("not a saved session".utf8), forKey: "v1_current_session")
        XCTAssertNil(SavedSession.load(from: defaults))
    }

    private func makeDefaults() throws -> UserDefaults {
        try makeTestDefaults()
    }
}
