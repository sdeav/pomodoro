import Foundation
import PomodoroCore
@testable import Pomodoro

/// A clock the test moves by hand.
final class ManualClock {
    var monotonic: TimeInterval = 1_000
    var wall = Date(timeIntervalSince1970: 1_800_000_000)

    func advance(_ seconds: TimeInterval) {
        monotonic += seconds
        wall += seconds
    }
}

/// An isolated environment per test: its own preferences, statistics and sound folder,
/// a manual clock and a settable idle time. Never touches the user's data.
final class TestHarness {
    let suiteName: String
    let clock = ManualClock()
    var idleSeconds: TimeInterval = 0
    private(set) var environment: AppEnvironment!

    /// Every test shares one suite name, wiped here and in `tearDown`; tests in a process run one
    /// at a time. A name per test left an empty plist in ~/Library/Preferences for each test ever
    /// run, as the test host rewrites a suite's file after it has been deleted.
    init() {
        suiteName = "com.local.Pomodoro.tests"
        environment = makeEnvironment(wipe: true)
    }

    var defaults: UserDefaults { environment.defaults }
    var stats: StatsStore { environment.stats }

    /// A fresh view model on this harness's storage, as if the app had just launched.
    func makeViewModel() -> TimerViewModel {
        TimerViewModel(environment: makeEnvironment(wipe: false))
    }

    /// Removes the preferences, their file and the sound folder.
    func tearDown() {
        environment.defaults.removePersistentDomain(forName: suiteName)
        CFPreferencesAppSynchronize(suiteName as CFString)
        let file = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Preferences/\(suiteName).plist")
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: environment.soundLibrary.customDirectory)
    }

    private func makeEnvironment(wipe: Bool) -> AppEnvironment {
        var env = AppEnvironment.isolated(suiteName: suiteName, wipe: wipe)
        let clock = clock
        env.now = { clock.monotonic }
        env.wallNow = { clock.wall }
        env.stats = StatsStore(defaults: env.defaults, now: { clock.wall })
        env.idleSeconds = { [unowned self] in self.idleSeconds }
        return env
    }
}
