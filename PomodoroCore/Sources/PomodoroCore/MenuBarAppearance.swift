import Foundation

/// How the menu bar countdown shows which kind of session is on.
public enum MenuBarAppearance: String, CaseIterable, Identifiable, Sendable {
    /// The countdown text itself is colored.
    case coloredCountdown
    /// Neutral text on a colored, rounded background.
    case coloredBackground
    /// A colored dot before neutral countdown text.
    case coloredDot

    public static let `default` = MenuBarAppearance.coloredCountdown
    public static let defaultsKey = "menuBarAppearance"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .coloredCountdown: return "Colored countdown"
        case .coloredBackground: return "Colored background"
        case .coloredDot: return "Colored dot + countdown"
        }
    }

    /// The stored choice, or the default when nothing (or something unknown) is stored.
    public static func load(from defaults: UserDefaults) -> MenuBarAppearance {
        defaults.string(forKey: defaultsKey).flatMap(MenuBarAppearance.init(rawValue:)) ?? .default
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

/// The color family of the menu bar countdown: red while work counts down, green while a break
/// does, gray whenever nothing counts down (paused, stopped or waiting at zero).
public enum MenuBarTint: Equatable, Sendable {
    case work, rest, idle

    public init(sessionType: SessionType, isRunning: Bool) {
        guard isRunning else { self = .idle; return }
        self = sessionType.isBreak ? .rest : .work
    }
}

public enum CountdownFormat {
    /// "MM:SS", or "MMM:SS" past 99 minutes; cheaper than String(format:), which matters once a second in the menu bar.
    public static func string(_ seconds: Int) -> String {
        let minutes = seconds / 60, secs = seconds % 60
        return (minutes < 10 ? "0" : "") + String(minutes) + (secs < 10 ? ":0" : ":") + String(secs)
    }

    /// The longest a countdown can be: the longest session or the longest extension.
    public static let maxSeconds = [
        SettingLimits.workMinutes.upperBound,
        SettingLimits.shortBreakMinutes.upperBound,
        SettingLimits.longBreakMinutes.upperBound,
        PomodoroTimerEngine.extensionRange.upperBound,
    ].max()! * 60

    /// A string as wide as any countdown, for fonts whose digits share one width: every digit a zero.
    public static let widestTemplate = String(string(maxSeconds).map { $0.isNumber ? "0" : $0 })
}
