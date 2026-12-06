import AppKit
import SwiftUI
import PomodoroCore
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var vm: TimerViewModel
    @State private var importError: String?
    @State private var showsSoundCredits = false

    var body: some View {
        ScrollView {
            content
        }
        .frame(width: 340, height: 640)
        .alert("Couldn’t import sound", isPresented: Binding(
            get: { importError != nil },
            set: { if !$0 { importError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {

            sectionLabel("Durations", icon: "clock")

            card {
                settingRow("Work session") {
                    NumberField(id: "workDuration", value: $vm.workDuration, range: SettingLimits.workMinutes, unit: "min")
                }
                Divider()
                settingRow("Short break") {
                    NumberField(id: "shortBreakDuration", value: $vm.shortBreakDuration, range: SettingLimits.shortBreakMinutes, unit: "min")
                }
                Divider()
                settingRow("Long break") {
                    NumberField(id: "longBreakDuration", value: $vm.longBreakDuration, range: SettingLimits.longBreakMinutes, unit: "min")
                }
            }

            sectionLabel("Behavior", icon: "gearshape")

            card {
                settingRow("Launch at Login") {
                    Toggle("", isOn: $vm.launchAtLogin).labelsHidden().accessibilityIdentifier("settings.launchAtLogin")
                }
                Divider()
                settingRow("Sessions before long break") {
                    NumberField(id: "sessionsBeforeLongBreak", value: $vm.sessionsBeforeLongBreak, range: SettingLimits.sessionsBeforeLongBreak)
                }
                Divider()
                settingRow("Long-break cycle") {
                    HStack(spacing: 8) {
                        Text("\(vm.cycleProgress) of \(vm.sessionsBeforeLongBreak) done")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Button("Reset") { vm.resetCycle() }
                            .controlSize(.small)
                            .accessibilityIdentifier("settings.resetCycle")
                            .disabled(vm.cycleProgress == 0)
                            .help("Start counting toward the long break again. Statistics are kept.")
                    }
                }
                Divider()
                settingRow("Daily goal") {
                    NumberField(id: "dailyGoal", value: $vm.dailyGoal, range: SettingLimits.dailyGoal, unit: "sessions")
                }
                Divider()
                settingRow("Automatically start next session") {
                    Toggle("", isOn: $vm.autoAdvance).labelsHidden().accessibilityIdentifier("settings.autoAdvance")
                }
                rowNote("When a session ends, the next one starts right away instead of waiting at 00:00 for you to choose. The alarm still plays.")
                Divider()
                settingRow("Menu bar appearance") {
                    Picker("", selection: $vm.menuBarAppearance) {
                        ForEach(MenuBarAppearance.allCases) { appearance in
                            Text(appearance.title).tag(appearance)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 200)
                    .accessibilityIdentifier("settings.menuBarAppearance")
                }
                Divider()
                settingRow("Show task name in menu bar") {
                    Toggle("", isOn: $vm.showTaskLabelInMenuBar).labelsHidden().accessibilityIdentifier("settings.showTaskLabelInMenuBar")
                }
                Divider()
                settingRow("Pause work when idle") {
                    Toggle("", isOn: $vm.idleDetectionEnabled).labelsHidden().accessibilityIdentifier("settings.idleDetectionEnabled")
                }
                if vm.idleDetectionEnabled {
                    Divider()
                    settingRow("Idle threshold") {
                        NumberField(id: "idlePauseThreshold", value: $vm.idlePauseThreshold, range: SettingLimits.idleMinutes, unit: "min")
                    }
                }
                Divider()
                settingRow("Completion panel on") {
                    Picker("", selection: $vm.completionPanelDisplay) {
                        ForEach(PanelDisplay.allCases) { display in
                            Text(display.title).tag(display)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                    .accessibilityIdentifier("settings.completionPanelDisplay")
                }
            }

            sectionLabel("Alarms", icon: "bell")

            card {
                alarmRows("Work ends", id: "workAlarm", settings: $vm.workAlarm)
                Divider()
                alarmRows("Break ends", id: "breakAlarm", settings: $vm.breakAlarm)
                Divider()
                settingRow("Repeat until acknowledged") {
                    Toggle("", isOn: $vm.repeatAlarmUntilAcknowledged).labelsHidden().accessibilityIdentifier("settings.repeatAlarmUntilAcknowledged")
                }
                rowNote("Replays the alarm every few seconds until you choose what comes next. Doesn’t apply when the next session starts automatically.")
                Divider()
                settingRow("Imported sounds") {
                    Button("Import…", action: importSound)
                        .controlSize(.small)
                }
                ForEach(vm.customSounds) { sound in
                    Divider()
                    settingRow(sound.displayName) {
                        Button {
                            vm.removeCustomSound(sound)
                        } label: {
                            Image(systemName: "trash").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove \(sound.displayName)")
                    }
                }
                Divider()
                soundCredits
            }

            sectionLabel("Shortcuts", icon: "keyboard")

            card {
                settingRow("Global shortcuts") {
                    Toggle("", isOn: $vm.hotkeysEnabled).labelsHidden().accessibilityIdentifier("settings.hotkeysEnabled")
                }
                if vm.hotkeysEnabled {
                    Divider()
                    settingRow("Start / Pause") {
                        KeyRecorder(
                            label: vm.toggleHotkeyLabel,
                            onStartRecording: { HotkeyManager.shared.unregister() },
                            onCancel: { if vm.hotkeysEnabled { HotkeyManager.shared.register() } },
                            onRecord: { code, mods, label in
                                vm.updateToggleHotkey(code: code, mods: mods, label: label)
                            }
                        )
                    }
                    Divider()
                    settingRow("Skip") {
                        KeyRecorder(
                            label: vm.skipHotkeyLabel,
                            onStartRecording: { HotkeyManager.shared.unregister() },
                            onCancel: { if vm.hotkeysEnabled { HotkeyManager.shared.register() } },
                            onRecord: { code, mods, label in
                                vm.updateSkipHotkey(code: code, mods: mods, label: label)
                            }
                        )
                    }
                }
            }

            Divider()

            HStack {
                Text("Version")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
        }
        .padding(16)
    }

    // MARK: - Alarms

    @ViewBuilder
    private func alarmRows(_ title: String, id: String, settings: Binding<AlarmSettings>) -> some View {
        settingRow(title) {
            HStack(spacing: 6) {
                Button { vm.previewAlarm(settings.wrappedValue) } label: {
                    Image(systemName: "speaker.wave.2")
                        .foregroundStyle(settings.wrappedValue.sound == .silent ? .tertiary : .secondary)
                }
                .buttonStyle(.plain)
                .disabled(settings.wrappedValue.sound == .silent)
                .help("Preview")
                .accessibilityIdentifier("settings.\(id).preview")

                Picker("", selection: settings.sound) {
                    Text("Silent").tag(AlarmSound.silent)
                    Divider()
                    ForEach(BuiltInSound.all) { sound in
                        Text(sound.title).tag(sound.alarmSound)
                    }
                    Divider()
                    ForEach(soundChoices(including: settings.wrappedValue.sound), id: \.self) { sound in
                        Text(sound.displayName).tag(sound)
                    }
                }
                .labelsHidden()
                .frame(width: 140)
                .accessibilityIdentifier("settings.\(id).sound")
            }
        }
        settingRow("Volume") {
            HStack(spacing: 6) {
                Image(systemName: "speaker.fill").font(.caption2).foregroundStyle(.tertiary)
                Slider(value: settings.volume, in: 0...1, onEditingChanged: { editing in
                    if !editing { vm.previewAlarm(settings.wrappedValue) }
                })
                .frame(width: 140)
                .accessibilityIdentifier("settings.\(id).volume")
                Image(systemName: "speaker.wave.3.fill").font(.caption2).foregroundStyle(.tertiary)
            }
            .disabled(settings.wrappedValue.sound == .silent)
        }
    }

    /// System sounds, then imported ones; keeps the current choice listed even if its file vanished.
    /// Built-in sounds are listed separately above these.
    private func soundChoices(including current: AlarmSound) -> [AlarmSound] {
        var choices = vm.systemSoundNames.map(AlarmSound.system) + vm.customSounds.map(\.alarmSound)
        let isBuiltIn = BuiltInSound.all.contains { $0.alarmSound == current }
        if current != .silent && !isBuiltIn && !choices.contains(current) { choices.append(current) }
        return choices
    }

    /// CC BY 4.0 attribution for the bundled sounds.
    private var soundCredits: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showsSoundCredits.toggle() }
            } label: {
                HStack {
                    Text("Built-in sound credits").font(.callout)
                    Spacer()
                    Image(systemName: showsSoundCredits ? "chevron.up" : "chevron.down")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(height: 26)

            if showsSoundCredits {
                ForEach(BuiltInSound.all) { sound in
                    Link(sound.title, destination: sound.sourceURL)
                        .font(.caption)
                }
                HStack(spacing: 0) {
                    Text("By ")
                    Link(BuiltInSound.creator, destination: BuiltInSound.creatorURL)
                    Text(" on Freesound, licensed ")
                    Link(BuiltInSound.license, destination: BuiltInSound.licenseURL)
                    Text(".")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
    }

    private func importSound() {
        let panel = NSOpenPanel()
        panel.title = "Import Alarm Sound"
        panel.allowedContentTypes = [.mp3, .wav, .mpeg4Audio, .aiff]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK else { return }
        var errors: [String] = []
        for url in panel.urls {
            do { _ = try vm.importSound(from: url) }
            catch { errors.append(error.localizedDescription) }
        }
        if !errors.isEmpty { importError = errors.joined(separator: "\n") }
    }

    // MARK: - Subviews

    private func sectionLabel(_ text: String, icon: String) -> some View {
        Label(text, systemImage: icon)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) { content() }
            .background(Color(NSColor.controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.07), lineWidth: 1))
    }

    /// Explains the setting in the row above it.
    private func rowNote(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.top, -6)
            .padding(.bottom, 8)
    }

    private func settingRow<T: View>(_ label: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack {
            Text(label).font(.callout)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }
}

/// A number you can type or step. Typed values are checked with `NumericInput` when you
/// press Return or leave the field: out-of-range numbers are clamped, anything else is reverted.
private struct NumberField: View {
    /// Accessibility identifier stem: `settings.<id>` for the field, `settings.<id>.stepper` for the stepper.
    let id: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit: String? = nil

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var isValid: Bool { NumericInput.parse(text, in: range) != nil }

    var body: some View {
        HStack(spacing: 4) {
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .font(.callout.monospacedDigit())
                .frame(width: 44)
                .focused($isFocused)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.red.opacity(isValid ? 0 : 0.8), lineWidth: 1)
                )
                .onSubmit(commit)
                .onChange(of: isFocused) { focused in
                    if !focused { commit() }
                }
                .help("Whole number from \(range.lowerBound) to \(range.upperBound)")
                .accessibilityIdentifier("settings.\(id)")
            if let unit {
                Text(unit)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            // Steps from the typed number if there is one, so typing 30 and clicking + gives 31.
            Stepper("", onIncrement: { step(by: 1) }, onDecrement: { step(by: -1) })
                .labelsHidden()
                .accessibilityIdentifier("settings.\(id).stepper")
        }
        .onAppear { text = "\(value)" }
        .onChange(of: value) { newValue in text = "\(newValue)" }
        .onDisappear(perform: commit)
    }

    private func commit() {
        if let parsed = NumericInput.parse(text, in: range), parsed != value { value = parsed }
        text = "\(value)"
    }

    private func step(by delta: Int) {
        commit()
        let stepped = NumericInput.clamp(value + delta, to: range)
        if stepped != value { value = stepped }
    }
}

private struct KeyRecorder: View {
    let label: String
    let onStartRecording: () -> Void
    let onCancel: () -> Void
    let onRecord: (Int, Int, String) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    private static var isAnyRecording = false

    var body: some View {
        Button { toggleRecording() } label: {
            Text(isRecording ? "Press keys…" : label)
                .font(.caption.monospaced())
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(isRecording ? Color.accentColor.opacity(0.15) : Color(NSColor.controlColor))
                .foregroundStyle(isRecording ? Color.accentColor : .primary)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(isRecording ? Color.accentColor.opacity(0.4) : Color.white.opacity(0.1), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .onDisappear { stopRecording(cancelled: true) }
    }

    private func toggleRecording() {
        isRecording ? stopRecording(cancelled: true) : startRecording()
    }

    private func startRecording() {
        guard !KeyRecorder.isAnyRecording else { return }
        isRecording = true
        KeyRecorder.isAnyRecording = true
        onStartRecording()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard self.isRecording else { return event }
            if event.keyCode == 53 { // Escape cancels
                self.stopRecording(cancelled: true)
                return nil
            }
            let mods = self.carbonMods(from: event.modifierFlags)
            guard mods != 0 else { return nil }
            let display = self.modifierSymbols(mods) + self.keyLabel(for: event)
            self.onRecord(Int(event.keyCode), mods, display)
            self.stopRecording(cancelled: false)
            return nil
        }
    }

    private func stopRecording(cancelled: Bool) {
        guard isRecording else { return }
        isRecording = false
        KeyRecorder.isAnyRecording = false
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if cancelled { onCancel() }
    }

    private func carbonMods(from flags: NSEvent.ModifierFlags) -> Int {
        var c = 0
        if flags.contains(.control) { c |= 4096 }
        if flags.contains(.option)  { c |= 2048 }
        if flags.contains(.command) { c |= 256  }
        if flags.contains(.shift)   { c |= 512  }
        return c
    }

    private func modifierSymbols(_ mods: Int) -> String {
        var s = ""
        if mods & 4096 != 0 { s += "⌃" }
        if mods & 2048 != 0 { s += "⌥" }
        if mods & 256  != 0 { s += "⌘" }
        if mods & 512  != 0 { s += "⇧" }
        return s
    }

    private func keyLabel(for event: NSEvent) -> String {
        switch event.keyCode {
        case 49:  return "Space"
        case 36:  return "↩"
        case 48:  return "⇥"
        case 51:  return "⌫"
        case 117: return "⌦"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        default:  return (event.charactersIgnoringModifiers ?? "?").uppercased()
        }
    }
}
