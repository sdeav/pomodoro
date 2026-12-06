import Foundation

/// Allowed ranges for every numeric setting.
public enum SettingLimits {
    public static let workMinutes = 1...90
    public static let shortBreakMinutes = 1...30
    public static let longBreakMinutes = 1...60
    public static let sessionsBeforeLongBreak = 2...8
    public static let dailyGoal = 1...20
    public static let idleMinutes = 2...30
}

/// One validation rule for typed and stored numbers: whole numbers are clamped into range,
/// anything else is rejected so the field can fall back to its previous value.
public enum NumericInput {
    public static func parse(_ text: String, in range: ClosedRange<Int>) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let value = Int(trimmed) { return clamp(value, to: range) }
        // Too many digits for Int is still a number, just far too big.
        let digits = trimmed.hasPrefix("+") ? String(trimmed.dropFirst()) : trimmed
        if !digits.isEmpty, digits.allSatisfy(\.isASCIIDigit) { return range.upperBound }
        return nil
    }

    public static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// A stored value clamped into range, or `fallback` when nothing (or a non-positive value) is stored.
    public static func stored(_ key: String, in defaults: UserDefaults, range: ClosedRange<Int>, fallback: Int) -> Int {
        let value = defaults.integer(forKey: key)
        return value > 0 ? clamp(value, to: range) : fallback
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}

/// The session in progress, saved so it can be restored after the app restarts.
public struct SavedSession: Codable, Equatable, Sendable {
    public var engine: EngineSnapshot
    /// Stats log entry of the current work session, so extensions after a restart add to it.
    public var statsEntryID: UUID?

    public init(engine: EngineSnapshot, statsEntryID: UUID?) {
        self.engine = engine
        self.statsEntryID = statsEntryID
    }

    public static let defaultsKey = "v1_current_session"

    public static func load(from defaults: UserDefaults) -> SavedSession? {
        guard let data = defaults.data(forKey: defaultsKey) else { return nil }
        return try? JSONDecoder().decode(SavedSession.self, from: data)
    }

    public func save(to defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
