import Foundation

public enum TimerPhase: Equatable, Sendable {
    /// Full duration loaded, not started yet.
    case ready
    case running(deadline: TimeInterval)
    case paused(remaining: TimeInterval)
    /// Reached zero; nothing happens until the user picks what comes next.
    case awaitingDecision
}

public struct SessionCompletion: Codable, Equatable, Identifiable, Sendable {
    public let id: Int
    public let sessionType: SessionType
    /// The session the primary action (Take Break / Start Work) leads to.
    public let nextSessionType: SessionType
    public let isExtension: Bool
    /// Planned duration plus every completed extension, in whole minutes.
    public let totalMinutes: Int
    public let autoAdvanced: Bool
}

public enum TimerEvent: Equatable, Sendable {
    /// A work session reached zero for the first time — count it once.
    case workSessionRecorded(minutes: Int)
    /// An extension of an already-recorded work session reached zero — add its minutes only.
    case workSessionExtended(minutes: Int)
    case completed(SessionCompletion)
}

/// Deadline-based Pomodoro state machine. Every call takes the current time from a
/// monotonic clock, so the engine never drifts and is fully deterministic in tests.
public struct PomodoroTimerEngine: Equatable, Sendable {
    public static let extensionRange = 1...120

    public private(set) var durations: TimerDurations
    public var autoAdvance: Bool
    public private(set) var sessionType: SessionType = .work
    public private(set) var phase: TimerPhase = .ready
    public private(set) var plannedDuration: TimeInterval
    public private(set) var extensionDuration: TimeInterval = 0
    /// Work sessions completed since the last long break. Kept apart from daily stats:
    /// the Nth completion schedules the long break, and taking or skipping it starts a new cycle.
    public private(set) var completedInCycle: Int
    public private(set) var pendingCompletion: SessionCompletion?

    /// Break picked when the current work session first reached zero; extensions keep it.
    private var scheduledBreak: SessionType?
    /// Duration of the current countdown, including when it is an extension.
    public private(set) var currentSegment: TimeInterval
    private var isRunningExtension = false
    private var completionCount = 0

    public init(durations: TimerDurations, autoAdvance: Bool = false, completedInCycle: Int = 0) {
        self.durations = durations
        self.autoAdvance = autoAdvance
        self.completedInCycle = max(0, completedInCycle)
        plannedDuration = durations.work
        currentSegment = durations.work
    }

    // MARK: - Queries

    public var totalDuration: TimeInterval { plannedDuration + extensionDuration }

    public var isRunning: Bool {
        if case .running = phase { return true }
        return false
    }

    public var isAwaitingDecision: Bool { phase == .awaitingDecision }

    public func remaining(at now: TimeInterval) -> TimeInterval {
        switch phase {
        case .ready: return plannedDuration
        case .running(let deadline): return max(0, deadline - now)
        case .paused(let remaining): return remaining
        case .awaitingDecision: return 0
        }
    }

    /// Seconds shown on the clock: rounded up so a fresh session reads 25:00 and 00:00 means done.
    public func displaySeconds(at now: TimeInterval) -> Int {
        Int(remaining(at: now).rounded(.up))
    }

    /// When the clock next shows a different second (the deadline for the last one), or nil while
    /// nothing counts down. Waking only then keeps the display and completion exact at one wakeup a second.
    public func nextDisplayChange(after now: TimeInterval) -> TimeInterval? {
        guard case .running(let deadline) = phase else { return nil }
        let remaining = deadline - now
        guard remaining > 0 else { return now }
        // The display reads ceil(remaining); it drops by one when remaining reaches the next whole second below.
        return deadline - (remaining.rounded(.up) - 1)
    }

    public func progress(at now: TimeInterval) -> Double {
        guard totalDuration > 0 else { return 0 }
        return min(1, max(0, (totalDuration - remaining(at: now)) / totalDuration))
    }

    /// Filled cycle dots: the finished cycle stays full while its long break runs.
    public var cycleProgress: Int {
        sessionType == .longBreak ? durations.sessionsBeforeLongBreak
            : min(completedInCycle, durations.sessionsBeforeLongBreak)
    }

    /// What follows the current session if it ends or is skipped now.
    public var nextSessionType: SessionType {
        switch sessionType {
        case .work: return scheduledBreak ?? .shortBreak
        case .shortBreak, .longBreak: return .work
        }
    }

    // MARK: - Controls

    public mutating func start(at now: TimeInterval) {
        switch phase {
        case .ready: phase = .running(deadline: now + plannedDuration)
        case .paused(let remaining): phase = .running(deadline: now + remaining)
        case .running, .awaitingDecision: break
        }
    }

    public mutating func pause(at now: TimeInterval) {
        // Past the deadline the next tick completes the session instead.
        guard case .running(let deadline) = phase, now < deadline else { return }
        phase = .paused(remaining: deadline - now)
    }

    /// Restarts the current session from its full planned duration.
    public mutating func reset() {
        load(sessionType)
        phase = .ready
    }

    /// Skips forward. At zero this is the same as Skip Break / Start Work; mid-session it
    /// moves on without recording anything. Skipping a break always starts work right away.
    public mutating func skip(at now: TimeInterval) {
        if isAwaitingDecision {
            if sessionType == .work { _ = skipBreak(at: now) } else { _ = startWork(at: now) }
            return
        }
        let next = nextSessionType
        load(next)
        if next == .work || autoAdvance {
            phase = .running(deadline: now + plannedDuration)
        } else {
            phase = .ready
        }
    }

    /// Starts a fresh long-break cycle without touching the current session or any stats.
    public mutating func resetCycle() {
        completedInCycle = 0
    }

    public mutating func updateDurations(_ newDurations: TimerDurations) {
        durations = newDurations
        if phase == .ready {
            plannedDuration = durations.duration(for: sessionType)
            currentSegment = plannedDuration
        }
    }

    /// Advances the clock. Emits each completion exactly once, however often it is called.
    public mutating func tick(at now: TimeInterval) -> [TimerEvent] {
        guard case .running(let deadline) = phase, now >= deadline else { return [] }

        var events: [TimerEvent] = []
        let wasExtension = isRunningExtension
        if sessionType == .work {
            if wasExtension {
                events.append(.workSessionExtended(minutes: Self.minutes(currentSegment)))
            } else {
                completedInCycle += 1
                scheduledBreak = completedInCycle >= durations.sessionsBeforeLongBreak
                    ? .longBreak : .shortBreak
                events.append(.workSessionRecorded(minutes: Self.minutes(plannedDuration)))
            }
        }

        completionCount += 1
        let completion = SessionCompletion(
            id: completionCount,
            sessionType: sessionType,
            nextSessionType: nextSessionType,
            isExtension: wasExtension,
            totalMinutes: Self.minutes(totalDuration),
            autoAdvanced: autoAdvance
        )
        events.append(.completed(completion))

        if autoAdvance {
            begin(completion.nextSessionType, at: now)
        } else {
            phase = .awaitingDecision
            pendingCompletion = completion
        }
        return events
    }

    // MARK: - Decisions at zero

    @discardableResult
    public mutating func takeBreak(at now: TimeInterval, completionID: Int? = nil) -> Bool {
        guard accepts(completionID), sessionType == .work else { return false }
        begin(nextSessionType, at: now)
        return true
    }

    @discardableResult
    public mutating func skipBreak(at now: TimeInterval, completionID: Int? = nil) -> Bool {
        guard accepts(completionID), sessionType == .work else { return false }
        // Skipping the long break still closes the cycle.
        if scheduledBreak == .longBreak { completedInCycle = 0 }
        begin(.work, at: now)
        return true
    }

    @discardableResult
    public mutating func startWork(at now: TimeInterval, completionID: Int? = nil) -> Bool {
        guard accepts(completionID), sessionType.isBreak else { return false }
        begin(.work, at: now)
        return true
    }

    /// Continues the current session for `minutes` more; it completes (and alerts) again at the new deadline.
    @discardableResult
    public mutating func extend(byMinutes minutes: Int, at now: TimeInterval, completionID: Int? = nil) -> Bool {
        guard accepts(completionID), Self.extensionRange.contains(minutes) else { return false }
        let length = TimeInterval(minutes * 60)
        extensionDuration += length
        currentSegment = length
        isRunningExtension = true
        pendingCompletion = nil
        phase = .running(deadline: now + length)
        return true
    }

    // MARK: - Private

    private func accepts(_ completionID: Int?) -> Bool {
        guard isAwaitingDecision, let pending = pendingCompletion else { return false }
        return completionID == nil || completionID == pending.id
    }

    private mutating func begin(_ type: SessionType, at now: TimeInterval) {
        load(type)
        phase = .running(deadline: now + plannedDuration)
    }

    private mutating func load(_ type: SessionType) {
        if type == .work { scheduledBreak = nil }
        if type == .longBreak { completedInCycle = 0 }
        sessionType = type
        plannedDuration = durations.duration(for: type)
        extensionDuration = 0
        currentSegment = plannedDuration
        isRunningExtension = false
        pendingCompletion = nil
    }

    private static func minutes(_ seconds: TimeInterval) -> Int {
        Int((seconds / 60).rounded())
    }
}

// MARK: - Persistence

/// Engine state that survives an app restart. Running deadlines are stored as wall-clock
/// dates because the monotonic clock restarts with the Mac.
public struct EngineSnapshot: Codable, Equatable, Sendable {
    public enum Phase: Codable, Equatable, Sendable {
        case ready
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
        case awaitingDecision
    }

    public static let currentVersion = 1

    public var version = EngineSnapshot.currentVersion
    public var sessionType: SessionType
    public var phase: Phase
    public var plannedDuration: TimeInterval
    public var extensionDuration: TimeInterval
    public var currentSegment: TimeInterval
    public var isRunningExtension: Bool
    public var completedInCycle: Int
    public var scheduledBreak: SessionType?
    public var completionCount: Int
    public var pendingCompletion: SessionCompletion?
}

extension PomodoroTimerEngine {
    public func snapshot(monotonicNow: TimeInterval, wallNow: Date) -> EngineSnapshot {
        let storedPhase: EngineSnapshot.Phase
        switch phase {
        case .ready: storedPhase = .ready
        case .running(let deadline): storedPhase = .running(endsAt: wallNow.addingTimeInterval(deadline - monotonicNow))
        case .paused(let remaining): storedPhase = .paused(remaining: remaining)
        case .awaitingDecision: storedPhase = .awaitingDecision
        }
        return EngineSnapshot(
            sessionType: sessionType,
            phase: storedPhase,
            plannedDuration: plannedDuration,
            extensionDuration: extensionDuration,
            currentSegment: currentSegment,
            isRunningExtension: isRunningExtension,
            completedInCycle: completedInCycle,
            scheduledBreak: scheduledBreak,
            completionCount: completionCount,
            pendingCompletion: pendingCompletion
        )
    }

    /// Rebuilds a saved session. A session whose deadline passed while the app was closed
    /// completes on the next tick. Returns nil for snapshots that don't make sense.
    public init?(restoring snapshot: EngineSnapshot, durations: TimerDurations, autoAdvance: Bool,
                 monotonicNow: TimeInterval, wallNow: Date) {
        guard snapshot.version == EngineSnapshot.currentVersion,
              snapshot.plannedDuration > 0, snapshot.extensionDuration >= 0,
              snapshot.currentSegment > 0, snapshot.completedInCycle >= 0, snapshot.completionCount >= 0
        else { return nil }
        if snapshot.phase == .awaitingDecision {
            guard let pending = snapshot.pendingCompletion, pending.sessionType == snapshot.sessionType else { return nil }
        }
        if case .paused(let remaining) = snapshot.phase, !(remaining > 0) { return nil }

        self.init(durations: durations, autoAdvance: autoAdvance, completedInCycle: snapshot.completedInCycle)
        sessionType = snapshot.sessionType
        plannedDuration = snapshot.plannedDuration
        extensionDuration = snapshot.extensionDuration
        currentSegment = snapshot.currentSegment
        isRunningExtension = snapshot.isRunningExtension
        scheduledBreak = snapshot.sessionType == .work ? snapshot.scheduledBreak : nil
        completionCount = snapshot.completionCount
        switch snapshot.phase {
        case .ready:
            // Nothing started yet, so pick up any duration changed while the app was closed.
            plannedDuration = durations.duration(for: sessionType)
            currentSegment = plannedDuration
            extensionDuration = 0
            isRunningExtension = false
            phase = .ready
        case .running(let endsAt):
            phase = .running(deadline: monotonicNow + endsAt.timeIntervalSince(wallNow))
        case .paused(let remaining):
            phase = .paused(remaining: min(remaining, currentSegment))
        case .awaitingDecision:
            phase = .awaitingDecision
            pendingCompletion = snapshot.pendingCompletion
        }
    }
}
