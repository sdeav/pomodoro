import Foundation

private struct DayRecord: Codable {
    var sessions: Int = 0
    var focusMinutes: Int = 0
}

public final class StatsStore {
    public static let shared = StatsStore()

    private let defaults: UserDefaults
    private let now: () -> Date
    private let udKey = "v1_daily_stats"
    private var records: [String: DayRecord]

    public init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        if let data = defaults.data(forKey: udKey),
           let decoded = try? JSONDecoder().decode([String: DayRecord].self, from: data) {
            records = decoded
        } else {
            records = [:]
        }
        let logData = defaults.data(forKey: "v1_session_log")
        if let data = logData,
           let decoded = try? JSONDecoder().decode([SessionEntry].self, from: data) {
            sessionLog = decoded
        } else {
            sessionLog = []
        }
    }

    public var todaySessions: Int     { records[todayKey]?.sessions     ?? 0 }
    public var todayFocusMinutes: Int { records[todayKey]?.focusMinutes ?? 0 }

    public var weekSessions: Int {
        let cal = Calendar.current
        return (0..<7).reduce(0) { sum, i in
            guard let d = cal.date(byAdding: .day, value: -i, to: now()) else { return sum }
            return sum + (records[key(for: d)]?.sessions ?? 0)
        }
    }

    public var currentStreak: Int {
        let cal = Calendar.current
        var streak = 0
        var date = now()

        if todaySessions > 0 {
            streak = 1
            date = cal.date(byAdding: .day, value: -1, to: date) ?? date
        } else {
            guard let prev = cal.date(byAdding: .day, value: -1, to: date) else { return 0 }
            date = prev
            guard (records[key(for: date)]?.sessions ?? 0) > 0 else { return 0 }
            streak = 1
            date = cal.date(byAdding: .day, value: -1, to: date) ?? date
        }

        while true {
            guard (records[key(for: date)]?.sessions ?? 0) > 0,
                  let prev = cal.date(byAdding: .day, value: -1, to: date) else { break }
            streak += 1
            date = prev
        }
        return streak
    }

    public struct DayStat {
        public let date: Date
        public let sessions: Int
        public let focusMinutes: Int
        public var isToday: Bool { Calendar.current.isDateInToday(date) }

        public init(date: Date, sessions: Int, focusMinutes: Int) {
            self.date = date
            self.sessions = sessions
            self.focusMinutes = focusMinutes
        }
    }

    public func history(days n: Int) -> [DayStat] {
        let cal = Calendar.current
        return (0..<n).compactMap { i -> DayStat? in
            guard let d = cal.date(byAdding: .day, value: -(n - 1 - i), to: now()) else { return nil }
            let r = records[key(for: d)] ?? DayRecord()
            return DayStat(date: d, sessions: r.sessions, focusMinutes: r.focusMinutes)
        }
    }

    // MARK: - Session log

    public struct SessionEntry: Codable, Identifiable {
        public var id: UUID = UUID()
        public let timestamp: Date
        public var durationMinutes: Int
        public let taskLabel: String
    }

    private let logKey = "v1_session_log"
    public private(set) var sessionLog: [SessionEntry]

    public func recentEntries(days: Int) -> [SessionEntry] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: now()) ?? now()
        return sessionLog.filter { $0.timestamp >= cutoff }
    }

    public func recentLabels(limit: Int = 8) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in sessionLog.reversed() {
            let label = entry.taskLabel.trimmingCharacters(in: .whitespaces)
            guard !label.isEmpty, !seen.contains(label) else { continue }
            seen.insert(label)
            result.append(label)
            if result.count >= limit { break }
        }
        return result
    }

    // MARK: - Record

    public var allTimeSessions:    Int { records.values.reduce(0) { $0 + $1.sessions } }
    public var allTimeFocusMinutes: Int { records.values.reduce(0) { $0 + $1.focusMinutes } }

    @discardableResult
    public func recordSession(durationMinutes: Int, taskLabel: String = "") -> SessionEntry.ID {
        var record = records[todayKey] ?? DayRecord()
        record.sessions += 1
        record.focusMinutes += durationMinutes
        records[todayKey] = record

        let entry = SessionEntry(timestamp: now(), durationMinutes: durationMinutes, taskLabel: taskLabel)
        sessionLog.append(entry)
        if sessionLog.count > 500 { sessionLog.removeFirst(sessionLog.count - 500) }
        persistLog()
        persist()
        return entry.id
    }

    /// Adds extension minutes to an already-recorded session without counting another session.
    /// The minutes land on the day the session was first recorded.
    public func extendSession(id: SessionEntry.ID, byMinutes minutes: Int) {
        guard minutes > 0 else { return }
        var dayKey = todayKey
        if let index = sessionLog.firstIndex(where: { $0.id == id }) {
            sessionLog[index].durationMinutes += minutes
            dayKey = key(for: sessionLog[index].timestamp)
            persistLog()
        }
        var record = records[dayKey] ?? DayRecord()
        record.focusMinutes += minutes
        records[dayKey] = record
        persist()
    }

    private var todayKey: String { key(for: now()) }

    private func key(for date: Date) -> String {
        DateFormatter.yyyyMMdd.string(from: date)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(records) {
            defaults.set(data, forKey: udKey)
        }
    }

    private func persistLog() {
        if let data = try? JSONEncoder().encode(sessionLog) {
            defaults.set(data, forKey: logKey)
        }
    }
}

/// Turns engine events into stats writes, so an extended session is counted once
/// and only its extra minutes are added afterwards.
public final class StatsRecorder {
    private let store: StatsStore
    /// Log entry of the work session being extended; saved with the session so extensions survive a restart.
    public var currentEntryID: StatsStore.SessionEntry.ID?

    public init(store: StatsStore) {
        self.store = store
    }

    public func handle(_ event: TimerEvent, taskLabel: String) {
        switch event {
        case .workSessionRecorded(let minutes):
            currentEntryID = store.recordSession(durationMinutes: minutes, taskLabel: taskLabel)
        case .workSessionExtended(let minutes):
            if let id = currentEntryID {
                store.extendSession(id: id, byMinutes: minutes)
            }
        case .completed:
            break
        }
    }
}

extension DateFormatter {
    public static let yyyyMMdd: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        return f
    }()
}
