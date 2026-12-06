import Foundation

public enum SessionType: String, CaseIterable, Codable, Sendable {
    case work = "Work"
    case shortBreak = "Short Break"
    case longBreak = "Long Break"

    public var sfSymbol: String {
        switch self {
        case .work: return "timer"
        case .shortBreak: return "cup.and.saucer"
        case .longBreak: return "leaf"
        }
    }

    public var isBreak: Bool { self != .work }
}

public struct TimerDurations: Equatable, Sendable {
    public var work: TimeInterval
    public var shortBreak: TimeInterval
    public var longBreak: TimeInterval
    public var sessionsBeforeLongBreak: Int

    public init(workMinutes: Int, shortBreakMinutes: Int, longBreakMinutes: Int, sessionsBeforeLongBreak: Int) {
        work = TimeInterval(max(workMinutes, 1) * 60)
        shortBreak = TimeInterval(max(shortBreakMinutes, 1) * 60)
        longBreak = TimeInterval(max(longBreakMinutes, 1) * 60)
        self.sessionsBeforeLongBreak = max(sessionsBeforeLongBreak, 1)
    }

    public func duration(for type: SessionType) -> TimeInterval {
        switch type {
        case .work: return work
        case .shortBreak: return shortBreak
        case .longBreak: return longBreak
        }
    }
}

/// Seconds on a clock that keeps counting while the Mac sleeps and ignores wall-clock changes.
public struct MonotonicClock: Sendable {
    public init() {}

    public func now() -> TimeInterval {
        TimeInterval(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000
    }
}
