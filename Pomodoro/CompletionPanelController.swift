import AppKit
import Combine
import PomodoroCore
import SwiftUI

/// Shows a floating, non-activating panel at the top centre of the primary or active screen
/// (per Settings) whenever the timer waits at zero, and hides it once a decision is made or the
/// user closes it. Dismissal lasts for the current completion.
final class CompletionPanelController: NSObject, NSWindowDelegate {
    private let viewModel: TimerViewModel
    private let present: (CompletionPanel) -> Void
    private var panel: CompletionPanel?
    private var shownCompletionID: Int?
    private var cancellable: AnyCancellable?

    init(viewModel: TimerViewModel, present: @escaping (CompletionPanel) -> Void = { $0.orderFrontRegardless() }) {
        self.viewModel = viewModel
        self.present = present
        super.init()
        cancellable = viewModel.$pendingCompletion
            .combineLatest(viewModel.$dismissedCompletionID)
            .map { pending, dismissedID in pending?.id == dismissedID ? nil : pending }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] completion in
                if let completion { self?.show(completion) } else { self?.hide() }
            }
    }

    private func show(_ completion: SessionCompletion) {
        // One panel per completion: repeated publishes never stack panels.
        guard shownCompletionID != completion.id else { return }
        shownCompletionID = completion.id

        let model = CompletionPanelModel(
            completion: completion,
            durations: viewModel.durations,
            taskLabel: viewModel.taskLabel
        )
        let content = CompletionPanelView(model: model, viewModel: viewModel) { [weak self] action in
            self?.perform(action, completionID: model.completionID)
        }

        let panel = self.panel ?? CompletionPanel()
        panel.delegate = self
        // Escape while the panel has keyboard focus (see `CompletionPanel.cancelOperation`).
        panel.onCancel = { [weak self] in self?.perform(.dismiss, completionID: model.completionID) }
        let hosting = NSHostingView(rootView: content)
        let size = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: size)

        let background = NSVisualEffectView(frame: hosting.frame)
        background.material = .popover
        background.blendingMode = .behindWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        background.layer?.masksToBounds = true
        background.addSubview(hosting)
        hosting.autoresizingMask = [.width, .height]

        panel.contentView = background
        panel.setContentSize(size)
        panel.setFrameOrigin(origin(for: size))
        self.panel = panel
        // orderFrontRegardless shows the panel without activating Pomodoro or taking keyboard focus.
        present(panel)
        panel.makeFirstResponder(nil)
    }

    private func hide() {
        shownCompletionID = nil
        panel?.close()
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel, notification.object as? CompletionPanel === panel else { return }
        let completionID = shownCompletionID
        shownCompletionID = nil
        self.panel = nil
        panel.onCancel = nil
        panel.delegate = nil
        panel.contentView = nil
        if let completionID { viewModel.dismissCompletionPanel(completionID) }
    }

    private func perform(_ action: CompletionPanelModel.Action, completionID: Int) {
        switch action {
        case .takeBreak: viewModel.takeBreak(completionID)
        case .skipBreak: viewModel.skipBreak(completionID)
        case .startWork: viewModel.startWork(completionID)
        case .extend(let minutes): viewModel.extend(completionID, minutes: minutes)
        case .dismiss: viewModel.dismissCompletionPanel(completionID)
        }
    }

    private func origin(for size: CGSize) -> CGPoint {
        let screens = NSScreen.screens
        guard let index = PanelPlacement.screenIndex(
            for: viewModel.completionPanelDisplay,
            mouseLocation: NSEvent.mouseLocation,
            screenFrames: screens.map(\.frame)
        ) else { return .zero }
        return PanelPlacement.origin(for: size, in: screens[index].visibleFrame)
    }
}

final class CompletionPanel: NSPanel {
    /// Called for Escape; only reaches the panel while it is the key window, so Escape is never taken globally.
    var onCancel: (() -> Void)?

    init() {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 437, height: 184),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        // Becomes key only when the custom-minutes field is clicked.
        becomesKeyOnlyIfNeeded = true
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .alertPanel
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Sized about 15% above the system defaults so it reads at a glance.
private struct CompletionPanelView: View {
    let model: CompletionPanelModel
    /// Only the alarm state is observed while the panel is shown.
    let viewModel: TimerViewModel
    let onAction: (CompletionPanelModel.Action) -> Void

    @State private var customMinutes = ""
    @State private var actionTaken = false
    @State private var isAlarmRepeating: Bool

    init(model: CompletionPanelModel, viewModel: TimerViewModel,
         onAction: @escaping (CompletionPanelModel.Action) -> Void) {
        self.model = model
        self.viewModel = viewModel
        self.onAction = onAction
        _isAlarmRepeating = State(initialValue: viewModel.isAlarmRepeating)
    }

    private var color: Color {
        switch model.sessionType {
        case .work:       return .red
        case .shortBreak: return .green
        case .longBreak:  return .teal
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: model.sessionType.sfSymbol)
                    .font(.system(size: 20))
                    .foregroundStyle(color)
                    .frame(width: 32)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.title)
                        .font(.system(size: 15, weight: .semibold))
                        .accessibilityIdentifier("panel.title")
                    Text(model.message)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if isAlarmRepeating {
                    Button { viewModel.silenceAlarm() } label: {
                        Image(systemName: "speaker.slash.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Silence the alarm")
                    .accessibilityIdentifier("panel.silence")
                }
                Button { act(.dismiss) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                // Escape, only while this panel has keyboard focus.
                .keyboardShortcut(.cancelAction)
                .help("Close without choosing (Esc)")
                .accessibilityLabel("Close")
                .accessibilityIdentifier("panel.close")
            }

            HStack(spacing: 9) {
                Button(model.primaryTitle) { act(model.primaryAction) }
                    .buttonStyle(.borderedProminent)
                    .tint(model.sessionType == .work ? .green : .red)
                    .accessibilityIdentifier("panel.primary")
                if let title = model.secondaryTitle, let action = model.secondaryAction {
                    Button(title) { act(action) }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("panel.secondary")
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: 15))
            .controlSize(.large)

            Divider()

            HStack(spacing: 7) {
                Text("Extend")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                ForEach(CompletionPanelModel.quickExtensions, id: \.self) { minutes in
                    Button("+\(minutes)") { act(.extend(minutes: minutes)) }
                        .buttonStyle(.bordered)
                        .help("Continue for \(minutes) more minute\(minutes == 1 ? "" : "s")")
                        .accessibilityIdentifier("panel.extend\(minutes)")
                }
                Spacer(minLength: 5)
                TextField("min", text: $customMinutes)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 56)
                    .multilineTextAlignment(.trailing)
                    .onSubmit(extendCustom)
                    .accessibilityIdentifier("panel.customMinutes")
                Button("Extend", action: extendCustom)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("panel.extendCustom")
                    .disabled(CompletionPanelModel.parseCustomMinutes(customMinutes) == nil)
            }
            .font(.system(size: 13))
            .controlSize(.regular)
        }
        .padding(18)
        .frame(width: 437)
        .overlay(alignment: .leading) {
            Rectangle().fill(color).frame(width: 5)
        }
        .onReceive(viewModel.$isAlarmRepeating.removeDuplicates()) { isAlarmRepeating = $0 }
    }

    private func extendCustom() {
        guard let minutes = CompletionPanelModel.parseCustomMinutes(customMinutes) else { return }
        act(.extend(minutes: minutes))
    }

    /// Guards against double clicks; the view model also ignores stale completion IDs.
    private func act(_ action: CompletionPanelModel.Action) {
        guard !actionTaken else { return }
        actionTaken = true
        onAction(action)
    }
}
