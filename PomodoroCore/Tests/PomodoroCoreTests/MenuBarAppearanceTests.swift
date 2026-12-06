import XCTest
@testable import PomodoroCore

final class MenuBarAppearanceTests: XCTestCase {
    func testDefaultIsColoredCountdown() {
        XCTAssertEqual(MenuBarAppearance.default, .coloredCountdown)
    }

    func testCasesHaveExpectedTitles() {
        XCTAssertEqual(Set(MenuBarAppearance.allCases), [.coloredCountdown, .coloredBackground, .coloredDot])
        XCTAssertEqual(MenuBarAppearance.coloredCountdown.title, "Colored countdown")
        XCTAssertEqual(MenuBarAppearance.coloredBackground.title, "Colored background")
        XCTAssertEqual(MenuBarAppearance.coloredDot.title, "Colored dot + countdown")
    }

    func testLoadingFromFreshDefaultsReturnsDefault() throws {
        try withFreshDefaults { defaults in
            XCTAssertEqual(MenuBarAppearance.load(from: defaults), .coloredCountdown)
        }
    }

    func testEachAppearanceRoundTripsThroughDefaults() throws {
        try withFreshDefaults { defaults in
            for appearance in MenuBarAppearance.allCases {
                appearance.save(to: defaults)
                XCTAssertEqual(MenuBarAppearance.load(from: defaults), appearance, appearance.rawValue)
            }
        }
    }

    func testUnknownStoredValueFallsBackToDefault() throws {
        try withFreshDefaults { defaults in
            defaults.set("unknown-appearance", forKey: MenuBarAppearance.defaultsKey)
            XCTAssertEqual(MenuBarAppearance.load(from: defaults), .coloredCountdown)
        }
    }

    func testRunningSessionsUseWorkOrRestTint() {
        XCTAssertEqual(MenuBarTint(sessionType: .work, isRunning: true), .work)
        XCTAssertEqual(MenuBarTint(sessionType: .shortBreak, isRunning: true), .rest)
        XCTAssertEqual(MenuBarTint(sessionType: .longBreak, isRunning: true), .rest)
    }

    func testSessionsThatAreNotRunningUseIdleTint() {
        for sessionType in SessionType.allCases {
            XCTAssertEqual(MenuBarTint(sessionType: sessionType, isRunning: false), .idle, "\(sessionType)")
        }
    }

    func testCountdownStringsAtMinuteAndHourBoundaries() {
        let examples = [(0, "00:00"), (59, "00:59"), (60, "01:00"), (1500, "25:00"),
                        (5999, "99:59"), (7200, "120:00")]

        for (seconds, expected) in examples {
            XCTAssertEqual(CountdownFormat.string(seconds), expected, "\(seconds) seconds")
        }
    }

    func testWidestTemplateMatchesMaximumCountdownLength() {
        XCTAssertEqual(CountdownFormat.maxSeconds, 120 * 60)
        XCTAssertEqual(CountdownFormat.widestTemplate, "000:00")
        XCTAssertEqual(CountdownFormat.widestTemplate.count, CountdownFormat.string(CountdownFormat.maxSeconds).count)
    }

    private func withFreshDefaults(_ test: (UserDefaults) -> Void) throws {
        let suiteName = "MenuBarAppearanceTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        test(defaults)
    }
}
