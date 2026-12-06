import CoreGraphics
import Foundation
import PomodoroCore

/// Where the app keeps its state and how it reads time and idleness.
///
/// The live app uses the real ones. Unit tests and UI tests run with `-UITesting` (or under XCTest)
/// get an isolated copy, so they never touch the user's preferences, statistics, imported sounds,
/// login items or global hotkeys.
struct AppEnvironment {
    var defaults: UserDefaults
    var stats: StatsStore
    var soundLibrary: SoundLibrary
    /// Monotonic seconds, used for session timing.
    var now: () -> TimeInterval
    var wallNow: () -> Date
    /// Clock seconds per real second; the timer schedules its wakeups in real time.
    var clockRate: Double = 1
    /// Seconds since the last keyboard, mouse or trackpad input.
    var idleSeconds: () -> TimeInterval
    /// Live only: tests must not change login items or grab the user's global shortcuts.
    var touchesSystem: Bool

    static let current: AppEnvironment = {
        #if DEBUG
        let info = ProcessInfo.processInfo
        if info.arguments.contains("-UITesting") { return .uiTesting(arguments: info.arguments) }
        if info.environment["XCTestConfigurationFilePath"] != nil { return .isolated(suiteName: "com.local.Pomodoro.unittests") }
        #endif
        return .live
    }()

    static let live = AppEnvironment(
        defaults: .standard,
        stats: .shared,
        soundLibrary: SoundLibrary(),
        now: MonotonicClock().now,
        wallNow: Date.init,
        idleSeconds: {
            // kCGAnyInputEventType: keyboard, mouse, scroll and trackpad all count as activity.
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        },
        touchesSystem: true
    )

    #if DEBUG
    /// Empty preferences, statistics and sound folder of its own, wiped on creation.
    static func isolated(suiteName: String, wipe: Bool = true) -> AppEnvironment {
        let defaults = UserDefaults(suiteName: suiteName)!
        let sounds = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName + ".sounds", isDirectory: true)
        if wipe {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: sounds)
        }
        return AppEnvironment(
            defaults: defaults,
            stats: StatsStore(defaults: defaults),
            soundLibrary: SoundLibrary(customDirectory: sounds),
            now: MonotonicClock().now,
            wallNow: Date.init,
            idleSeconds: { 0 },
            touchesSystem: false
        )
    }

    /// UI tests: `-UITestingKeepState` relaunches on the previous run's state, `-UITestingClockScale N`
    /// runs session time N times faster and `-UITestingIdleSeconds N` reports that much idle time.
    private static func uiTesting(arguments: [String]) -> AppEnvironment {
        func value(after flag: String) -> Double? {
            arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? Double(arguments[$0 + 1]) : nil }
        }
        var env = isolated(suiteName: "com.local.Pomodoro.uitesting", wipe: !arguments.contains("-UITestingKeepState"))
        if let scale = value(after: "-UITestingClockScale"), scale > 0 {
            let clock = MonotonicClock()
            env.now = { clock.now() * scale }
            env.clockRate = scale
        }
        if let idle = value(after: "-UITestingIdleSeconds") {
            env.idleSeconds = { idle }
        }
        return env
    }
    #endif
}
