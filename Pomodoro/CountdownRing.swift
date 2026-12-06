import SwiftUI

/// What the status line under the time shows, apart from the countdown itself.
struct TimerStatus: Equatable {
    var isAwaitingDecision: Bool
    var isPausedForIdle: Bool
    var isRunning: Bool
    var taskLabel: String
    var secretActive: Bool

    init(_ vm: TimerViewModel, secretActive: Bool) {
        isAwaitingDecision = vm.isAwaitingDecision
        isPausedForIdle = vm.isPausedForIdle
        isRunning = vm.isRunning
        taskLabel = vm.taskLabel
        self.secretActive = secretActive
    }

    func label(hasProgress: Bool) -> String {
        if secretActive { return "🎉 you found it!" }
        if isAwaitingDecision { return "time's up" }
        if isPausedForIdle { return "paused · idle" }
        if isRunning {
            switch taskLabel.trimmingCharacters(in: .whitespaces).lowercased() {
            case "🍅":                  return "🍅 in progress"
            case "coffee", "☕":        return "☕ brewing"
            case "42":                  return "the answer 🌌"
            case "debug", "debugging": return "🐛 squashing bugs"
            default:                    return "in progress"
            }
        }
        return hasProgress ? "paused" : "ready"
    }
}

/// The popover's ring, time and status line. The only part of the popover that changes every
/// second, so a tick redraws just this. The popover is built for each showing and released on
/// close, so nothing here updates while it is closed.
struct CountdownRing: View {
    @ObservedObject var countdown: Countdown
    let status: TimerStatus
    let color: Color
    let diameter: CGFloat
    let lineWidth: CGFloat
    let timeSize: CGFloat
    let spacing: CGFloat
    let statusFont: Font
    /// Prefix for the time and status accessibility identifiers.
    let identifierPrefix: String?

    var body: some View {
        let statusLabel = status.label(hasProgress: countdown.progress > 0)
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.15), lineWidth: lineWidth)
                .frame(width: diameter, height: diameter)

            Circle()
                .trim(from: 0, to: countdown.progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .frame(width: diameter, height: diameter)
                .rotationEffect(.degrees(-90))

            VStack(spacing: spacing) {
                Text(countdown.formattedTime)
                    .font(.system(size: timeSize, weight: .thin, design: .monospaced))
                    .accessibilityIdentifier(identifierPrefix.map { "\($0).time" } ?? "")

                Text(statusLabel)
                    .font(statusFont)
                    .foregroundStyle(.secondary)
                    .id("status-\(statusLabel)")
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.25), value: statusLabel)
                    .accessibilityIdentifier(identifierPrefix.map { "\($0).status" } ?? "")
            }
        }
    }
}
