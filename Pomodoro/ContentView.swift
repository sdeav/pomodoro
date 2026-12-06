import SwiftUI
import PomodoroCore

struct ContentView: View {
    @EnvironmentObject var vm: TimerViewModel
    @State private var breakPrompt: String = ""
    @State private var ringTapCount = 0
    @State private var secretActive = false
    @FocusState private var isTaskFieldFocused: Bool

    private static let breakPrompts = [
        "Stand up and stretch for a minute.",
        "Get some water.",
        "Look out a window — give your eyes a rest.",
        "Take 5 slow, deep breaths.",
        "Roll your shoulders back and relax your jaw.",
        "Walk to another room and back.",
        "Close your eyes and rest for 30 seconds.",
        "Do a quick neck stretch — left, right, forward.",
        "Step outside if you can — even for 60 seconds.",
        "Refill your coffee or tea.",
    ]

    private var sessionColor: Color {
        switch vm.sessionType {
        case .work: return .red
        case .shortBreak: return .green
        case .longBreak: return .teal
        }
    }

    var body: some View {
        VStack(spacing: 20) {
            // Header
            HStack {
                HStack(spacing: 7) {
                    Image(systemName: vm.sessionType.sfSymbol)
                        .foregroundStyle(sessionColor)
                        .id("icon-\(vm.sessionType)")
                        .transition(.scale(scale: 0.6).combined(with: .opacity))

                    Text(vm.sessionType.rawValue)
                        .font(.headline)
                        .id("label-\(vm.sessionType)")
                        .transition(.opacity)
                        .accessibilityIdentifier("popover.session")
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.75), value: vm.sessionType)

                Spacer()

                Button {
                    StatsWindowController.shared.open()
                } label: {
                    Image(systemName: "chart.bar")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("popover.stats")

                Button {
                    SettingsWindowController.shared.open(viewModel: vm)
                } label: {
                    Image(systemName: "gearshape")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("popover.settings")
            }

            // Task label + autocomplete
            VStack(spacing: 4) {
                TextField("What are you working on?", text: $vm.taskLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .focused($isTaskFieldFocused)
                    .accessibilityIdentifier("popover.task")

                if isTaskFieldFocused && !filteredSuggestions.isEmpty {
                    taskSuggestionsView
                }
            }

            // Progress ring: built only while the popover is open.
            CountdownRing(
                countdown: vm.countdown, status: TimerStatus(vm, secretActive: secretActive),
                color: sessionColor,
                diameter: 180, lineWidth: 10, timeSize: 40, spacing: 4, statusFont: .caption2,
                identifierPrefix: "popover"
            )
            .onTapGesture {
                ringTapCount += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { ringTapCount = 0 }
                if ringTapCount >= 5 {
                    ringTapCount = 0
                    secretActive = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { secretActive = false }
                }
            }

            // Pomodoro dots
            HStack(spacing: 10) {
                ForEach(0..<vm.sessionsBeforeLongBreak, id: \.self) { i in
                    let filled = i < vm.cycleProgress
                    Circle()
                        .fill(filled ? sessionColor : Color.secondary.opacity(0.25))
                        .frame(width: 8, height: 8)
                        .scaleEffect(filled ? 1.25 : 1.0)
                        .animation(.spring(response: 0.3, dampingFraction: 0.5), value: filled)
                }
            }

            // Break prompt
            if vm.sessionType != .work, !breakPrompt.isEmpty {
                Text(breakPrompt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Controls
            HStack(spacing: 14) {
                Button("Reset") { vm.reset() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("popover.reset")

                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        vm.toggleTimer()
                    }
                } label: {
                    Text(vm.primaryActionTitle)
                        .frame(minWidth: 56)
                        .contentTransition(.interpolate)
                }
                .buttonStyle(.borderedProminent)
                .tint(sessionColor)
                .animation(.easeInOut(duration: 0.2), value: sessionColor)
                .accessibilityIdentifier("popover.primary")

                Button(vm.skipActionTitle) { vm.skip() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("popover.skip")
            }

            Divider()

            // Footer
            goalFooter
        }
        .padding(24)
        .frame(width: 300)
        .animation(.easeInOut(duration: 0.35), value: vm.sessionType)
        .onAppear {
            if vm.sessionType != .work {
                breakPrompt = ContentView.breakPrompts.randomElement() ?? ""
            }
        }
        .onChange(of: vm.sessionType) { type in
            if type != .work {
                breakPrompt = ContentView.breakPrompts.randomElement() ?? ""
            }
        }
    }

    // MARK: - Autocomplete

    private var filteredSuggestions: [String] {
        let all = AppEnvironment.current.stats.recentLabels(limit: 8)
        let q = vm.taskLabel.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return all }
        return all.filter { $0.localizedCaseInsensitiveContains(q) && $0.lowercased() != q.lowercased() }
    }

    private var taskSuggestionsView: some View {
        VStack(spacing: 0) {
            ForEach(Array(filteredSuggestions.prefix(5).enumerated()), id: \.element) { idx, label in
                if idx > 0 { Divider() }
                Button {
                    vm.taskLabel = label
                    isTaskFieldFocused = false
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                        Text(label)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .background(Color(NSColor.controlBackgroundColor))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 3, y: 2)
    }

    private var goalFooter: some View {
        let done    = vm.todaySessions
        let goal    = vm.dailyGoal
        let reached = done >= goal

        return VStack(spacing: 6) {
            HStack {
                Image(systemName: reached ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(reached ? .green : sessionColor)
                    .font(.caption)

                Text(reached ? "Goal reached · \(done) sessions" : "\(done) of \(goal) sessions today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.4), value: done)

                Spacer()

                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.12))
                        .frame(height: 3)
                    Capsule()
                        .fill(reached ? Color.green : sessionColor)
                        .frame(
                            width: goal > 0
                                ? min(geo.size.width * CGFloat(done) / CGFloat(goal), geo.size.width)
                                : 0,
                            height: 3
                        )
                        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: done)
                }
            }
            .frame(height: 3)
        }
    }
}
