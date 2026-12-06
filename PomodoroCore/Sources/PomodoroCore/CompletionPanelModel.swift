import CoreGraphics
import Foundation

/// Text and actions for the floating panel shown when a session reaches zero.
public struct CompletionPanelModel: Equatable {
    public enum Action: Equatable {
        case takeBreak
        case skipBreak
        case startWork
        case extend(minutes: Int)
        /// Closes the panel and leaves the decision pending.
        case dismiss
    }

    public static let quickExtensions = [1, 3, 5]

    public let completionID: Int
    public let sessionType: SessionType
    public let title: String
    public let message: String
    public let primaryTitle: String
    public let primaryAction: Action
    public let secondaryTitle: String?
    public let secondaryAction: Action?

    public init(completion: SessionCompletion, durations: TimerDurations, taskLabel: String = "") {
        completionID = completion.id
        sessionType = completion.sessionType
        let next = completion.nextSessionType
        let nextMinutes = Int(durations.duration(for: next) / 60)
        let label = taskLabel.trimmingCharacters(in: .whitespaces)

        switch completion.sessionType {
        case .work:
            title = completion.isExtension ? "Extended focus complete" : "Focus session complete"
            let done = label.isEmpty ? "\(completion.totalMinutes) min focused" : "\(label) · \(completion.totalMinutes) min"
            message = "\(done). Up next: \(next.rawValue.lowercased()), \(nextMinutes) min."
            primaryTitle = next == .longBreak ? "Take Long Break" : "Take Break"
            primaryAction = .takeBreak
            secondaryTitle = "Skip Break"
            secondaryAction = .skipBreak
        case .shortBreak, .longBreak:
            title = completion.sessionType == .longBreak ? "Long break over" : "Short break over"
            message = "Ready to focus? Next work session: \(nextMinutes) min."
            primaryTitle = "Start Work"
            primaryAction = .startWork
            secondaryTitle = nil
            secondaryAction = nil
        }
    }

    /// Parses the custom-extension field; nil unless it's a whole number of minutes in range.
    public static func parseCustomMinutes(_ text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)),
              PomodoroTimerEngine.extensionRange.contains(value) else { return nil }
        return value
    }
}

/// Which screen the completion panel appears on.
public enum PanelDisplay: String, CaseIterable, Identifiable, Sendable {
    /// The screen with the menu bar.
    case primary
    /// The screen under the mouse pointer.
    case active

    public static let `default` = PanelDisplay.primary

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .primary: return "Primary display"
        case .active: return "Active display"
        }
    }
}

public enum PanelPlacement {
    /// Index of the screen to use; `screenFrames` follows `NSScreen.screens`, whose first entry is the primary display.
    public static func screenIndex(for display: PanelDisplay, mouseLocation: CGPoint, screenFrames: [CGRect]) -> Int? {
        switch display {
        case .primary: return screenFrames.isEmpty ? nil : 0
        case .active: return screenIndex(containing: mouseLocation, screenFrames: screenFrames)
        }
    }

    /// Index of the screen under `point`, falling back to the first screen.
    public static func screenIndex(containing point: CGPoint, screenFrames: [CGRect]) -> Int? {
        guard !screenFrames.isEmpty else { return nil }
        return screenFrames.firstIndex { $0.contains(point) } ?? 0
    }

    /// Top-centre origin (AppKit coordinates, y up) inside a screen's visible frame.
    public static func origin(for size: CGSize, in visibleFrame: CGRect, topMargin: CGFloat = 12) -> CGPoint {
        let x = visibleFrame.midX - size.width / 2
        let clampedX = min(max(x, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - size.width))
        let y = max(visibleFrame.minY, visibleFrame.maxY - size.height - topMargin)
        return CGPoint(x: clampedX.rounded(), y: y.rounded())
    }
}

public enum IdlePolicy {
    public enum Action: Equatable {
        case none
        case pause
        case resume
    }

    /// Activity within this many seconds counts as "back at the keyboard".
    public static let resumeThreshold: TimeInterval = 5

    /// Idle detection only ever touches work sessions.
    public static func evaluate(enabled: Bool,
                                sessionType: SessionType,
                                isRunning: Bool,
                                isPausedForIdle: Bool,
                                idleSeconds: TimeInterval,
                                thresholdSeconds: TimeInterval) -> Action {
        guard enabled, sessionType == .work else { return .none }
        if isPausedForIdle {
            return idleSeconds < resumeThreshold ? .resume : .none
        }
        if isRunning, idleSeconds >= thresholdSeconds { return .pause }
        return .none
    }
}
