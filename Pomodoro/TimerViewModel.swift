import AppKit
import Combine
import PomodoroCore
import ServiceManagement

/// The part of the timer's state that changes every second, published apart from the view model so
/// views that don't show the countdown (Settings, most of the main window) never redraw on a tick.
final class Countdown: ObservableObject {
    @Published fileprivate(set) var timeRemaining: Int
    @Published fileprivate(set) var sessionStartDuration: Int

    fileprivate init(timeRemaining: Int, sessionStartDuration: Int) {
        self.timeRemaining = timeRemaining
        self.sessionStartDuration = sessionStartDuration
    }

    var progress: Double {
        guard sessionStartDuration > 0 else { return 0 }
        return Double(sessionStartDuration - timeRemaining) / Double(sessionStartDuration)
    }

    var formattedTime: String { Countdown.format(timeRemaining) }

    static func format(_ seconds: Int) -> String { CountdownFormat.string(seconds) }
}

final class TimerViewModel: ObservableObject {
    /// Remaining and total seconds; observe this, not the view model, to follow the countdown.
    let countdown: Countdown
    var countdownSegmentSeconds: Int { Int(engine.currentSegment.rounded(.up)) }
    @Published private(set) var isRunning = false
    @Published private(set) var sessionType: SessionType = .work
    /// Work sessions completed today, from the stats store.
    @Published private(set) var todaySessions = 0
    /// Filled dots in the long-break cycle; independent of daily stats.
    @Published private(set) var cycleProgress = 0
    /// Set while the timer waits at zero for the user's decision.
    @Published private(set) var pendingCompletion: SessionCompletion?
    /// The pending completion whose panel the user closed without deciding; persisted so the
    /// panel stays closed across relaunches, and cleared once that completion is no longer pending.
    @Published private(set) var dismissedCompletionID: Int? {
        didSet { defaults.set(dismissedCompletionID, forKey: "dismissedCompletionID") }
    }
    @Published private(set) var isPausedForIdle = false

    // Numeric settings are clamped into SettingLimits however they're set; see `clamp(_:to:)`.
    @Published var workDuration: Int {
        didSet {
            guard clamp(\.workDuration, to: SettingLimits.workMinutes) else { return }
            defaults.set(workDuration, forKey: "workDuration"); applyDurations()
        }
    }
    @Published var shortBreakDuration: Int {
        didSet {
            guard clamp(\.shortBreakDuration, to: SettingLimits.shortBreakMinutes) else { return }
            defaults.set(shortBreakDuration, forKey: "shortBreakDuration"); applyDurations()
        }
    }
    @Published var longBreakDuration: Int {
        didSet {
            guard clamp(\.longBreakDuration, to: SettingLimits.longBreakMinutes) else { return }
            defaults.set(longBreakDuration, forKey: "longBreakDuration"); applyDurations()
        }
    }
    @Published var sessionsBeforeLongBreak: Int {
        didSet {
            guard clamp(\.sessionsBeforeLongBreak, to: SettingLimits.sessionsBeforeLongBreak) else { return }
            defaults.set(sessionsBeforeLongBreak, forKey: "sessionsBeforeLongBreak"); applyDurations()
        }
    }
    @Published var dailyGoal: Int {
        didSet {
            guard clamp(\.dailyGoal, to: SettingLimits.dailyGoal) else { return }
            defaults.set(dailyGoal, forKey: "dailyGoal")
        }
    }
    /// Start the next session automatically instead of waiting for confirmation at zero.
    @Published var autoAdvance: Bool {
        didSet {
            defaults.set(autoAdvance, forKey: "autoAdvance")
            engine.autoAdvance = autoAdvance
        }
    }
    @Published var showTaskLabelInMenuBar: Bool {
        didSet { defaults.set(showTaskLabelInMenuBar, forKey: "showTaskLabelInMenuBar") }
    }
    @Published var menuBarAppearance: MenuBarAppearance {
        didSet { menuBarAppearance.save(to: defaults) }
    }
    @Published var hotkeysEnabled: Bool {
        didSet {
            defaults.set(hotkeysEnabled, forKey: "hotkeysEnabled")
            if hotkeysEnabled { HotkeyManager.shared.register() } else { HotkeyManager.shared.unregister() }
        }
    }
    @Published var workAlarm: AlarmSettings {
        didSet { workAlarm.save(prefix: "work", to: defaults) }
    }
    @Published var breakAlarm: AlarmSettings {
        didSet { breakAlarm.save(prefix: "break", to: defaults) }
    }
    /// Keep replaying the alarm until the user picks what comes next.
    @Published var repeatAlarmUntilAcknowledged: Bool {
        didSet {
            defaults.set(repeatAlarmUntilAcknowledged, forKey: "repeatAlarmUntilAcknowledged")
            if !repeatAlarmUntilAcknowledged { silenceAlarm() }
        }
    }
    @Published private(set) var isAlarmRepeating = false
    @Published var completionPanelDisplay: PanelDisplay {
        didSet { defaults.set(completionPanelDisplay.rawValue, forKey: "completionPanelDisplay") }
    }
    @Published private(set) var customSounds: [CustomSound] = []
    let systemSoundNames: [String]
    @Published var launchAtLogin: Bool {
        didSet {
            guard !isSyncingLaunchAtLogin, environment.touchesSystem else { return }
            if launchAtLogin { try? SMAppService.mainApp.register() }
            else             { try? SMAppService.mainApp.unregister() }
            // Reflect what actually happened if registration failed.
            isSyncingLaunchAtLogin = true
            launchAtLogin = SMAppService.mainApp.status == .enabled
            isSyncingLaunchAtLogin = false
        }
    }
    @Published var idleDetectionEnabled: Bool {
        didSet {
            defaults.set(idleDetectionEnabled, forKey: "idleDetectionEnabled")
            updateIdleMonitor()
        }
    }
    @Published var idlePauseThreshold: Int {
        didSet {
            guard clamp(\.idlePauseThreshold, to: SettingLimits.idleMinutes) else { return }
            defaults.set(idlePauseThreshold, forKey: "idlePauseThreshold")
            // The pending check was timed for the old threshold.
            cancelIdleCheck()
            updateIdleMonitor()
        }
    }
    @Published var toggleHotkeyLabel: String
    @Published var skipHotkeyLabel: String
    @Published var taskLabel: String {
        didSet { defaults.set(taskLabel, forKey: "taskLabel") }
    }

    let soundLibrary: SoundLibrary
    let stats: StatsStore
    private let environment: AppEnvironment
    private var defaults: UserDefaults { environment.defaults }
    private lazy var alarmPlayer = AlarmPlayer(library: soundLibrary)
    private var engine: PomodoroTimerEngine
    private let statsRecorder: StatsRecorder
    private var tickTimer: Timer?
    /// Clock time the tick timer is aimed at; nil while nothing counts down. Read by tests.
    private(set) var tickTarget: TimeInterval?
    private var idleTimer: Timer?
    /// Real seconds until the scheduled idle check; nil while idle detection is not needed. Read by tests.
    private(set) var idleCheckDelay: TimeInterval?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var isSyncingLaunchAtLogin = false
    /// Engine state last written to disk; the engine only changes on actions and completions.
    private var savedEngine: PomodoroTimerEngine?

    init(environment: AppEnvironment = .current) {
        self.environment = environment
        stats = environment.stats
        statsRecorder = StatsRecorder(store: environment.stats)
        let ud = environment.defaults

        let work = NumericInput.stored("workDuration", in: ud, range: SettingLimits.workMinutes, fallback: 25)
        let short = NumericInput.stored("shortBreakDuration", in: ud, range: SettingLimits.shortBreakMinutes, fallback: 5)
        let long = NumericInput.stored("longBreakDuration", in: ud, range: SettingLimits.longBreakMinutes, fallback: 15)
        let sessions = NumericInput.stored("sessionsBeforeLongBreak", in: ud,
                                           range: SettingLimits.sessionsBeforeLongBreak, fallback: 4)

        workDuration = work
        shortBreakDuration = short
        longBreakDuration = long
        sessionsBeforeLongBreak = sessions
        dailyGoal = NumericInput.stored("dailyGoal", in: ud, range: SettingLimits.dailyGoal, fallback: 8)
        autoAdvance = ud.object(forKey: "autoAdvance") as? Bool ?? false
        showTaskLabelInMenuBar = ud.object(forKey: "showTaskLabelInMenuBar") as? Bool ?? false
        menuBarAppearance = MenuBarAppearance.load(from: ud)
        hotkeysEnabled = ud.object(forKey: "hotkeysEnabled") as? Bool ?? true
        workAlarm = AlarmSettings.load(prefix: "work", from: ud, fallback: .defaultWork)
        breakAlarm = AlarmSettings.load(prefix: "break", from: ud, fallback: .defaultBreak)
        repeatAlarmUntilAcknowledged = ud.object(forKey: "repeatAlarmUntilAcknowledged") as? Bool ?? false
        completionPanelDisplay = ud.string(forKey: "completionPanelDisplay").flatMap(PanelDisplay.init(rawValue:))
            ?? .default
        let library = environment.soundLibrary
        soundLibrary = library
        systemSoundNames = library.systemSoundNames()
        launchAtLogin = environment.touchesSystem && SMAppService.mainApp.status == .enabled
        idleDetectionEnabled = ud.object(forKey: "idleDetectionEnabled") as? Bool ?? true
        idlePauseThreshold = NumericInput.stored("idlePauseThreshold", in: ud, range: SettingLimits.idleMinutes, fallback: 5)
        toggleHotkeyLabel = ud.string(forKey: "toggleHotkeyLabel") ?? "⌃⌥Space"
        skipHotkeyLabel   = ud.string(forKey: "skipHotkeyLabel")   ?? "⌃⌥S"
        taskLabel         = ud.string(forKey: "taskLabel")         ?? ""

        let durations = TimerDurations(
            workMinutes: work,
            shortBreakMinutes: short,
            longBreakMinutes: long,
            sessionsBeforeLongBreak: sessions
        )
        let autoAdvance = ud.object(forKey: "autoAdvance") as? Bool ?? false
        // Pick up the session that was in progress when the app last quit.
        let saved = SavedSession.load(from: ud)
        let restored = saved.flatMap {
            PomodoroTimerEngine(restoring: $0.engine, durations: durations, autoAdvance: autoAdvance,
                                monotonicNow: environment.now(), wallNow: environment.wallNow())
        }
        engine = restored ?? PomodoroTimerEngine(durations: durations, autoAdvance: autoAdvance)
        countdown = Countdown(timeRemaining: Int(engine.plannedDuration), sessionStartDuration: Int(engine.totalDuration))
        if restored != nil { statsRecorder.currentEntryID = saved?.statsEntryID }
        // Checked against the restored completion by the sync below.
        dismissedCompletionID = ud.object(forKey: "dismissedCompletionID") as? Int
        customSounds = soundLibrary.customSounds()
        observeSleepAndWake()
        // Restored sessions resume ticking; one that ended while closed completes on the first tick.
        sync()
    }

    deinit {
        tickTimer?.invalidate()
        idleTimer?.invalidate()
        workspaceObservers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
    }

    func updateToggleHotkey(code: Int, mods: Int, label: String) {
        let ud = defaults
        let skipCode = ud.object(forKey: "skipHotkeyCode") as? Int ?? 1
        let skipMods = ud.object(forKey: "skipHotkeyMods") as? Int ?? 6144
        guard code != skipCode || mods != skipMods else {
            if hotkeysEnabled { HotkeyManager.shared.register() }
            return
        }
        ud.set(code, forKey: "toggleHotkeyCode")
        ud.set(mods, forKey: "toggleHotkeyMods")
        ud.set(label, forKey: "toggleHotkeyLabel")
        toggleHotkeyLabel = label
        if hotkeysEnabled { HotkeyManager.shared.register() }
    }

    func updateSkipHotkey(code: Int, mods: Int, label: String) {
        let ud = defaults
        let toggleCode = ud.object(forKey: "toggleHotkeyCode") as? Int ?? 49
        let toggleMods = ud.object(forKey: "toggleHotkeyMods") as? Int ?? 6144
        guard code != toggleCode || mods != toggleMods else {
            if hotkeysEnabled { HotkeyManager.shared.register() }
            return
        }
        ud.set(code, forKey: "skipHotkeyCode")
        ud.set(mods, forKey: "skipHotkeyMods")
        ud.set(label, forKey: "skipHotkeyLabel")
        skipHotkeyLabel = label
        if hotkeysEnabled { HotkeyManager.shared.register() }
    }

    var timeRemaining: Int { countdown.timeRemaining }
    var sessionStartDuration: Int { countdown.sessionStartDuration }
    var progress: Double { countdown.progress }
    var formattedTime: String { countdown.formattedTime }

    var isAwaitingDecision: Bool { pendingCompletion != nil }

    var durations: TimerDurations { engine.durations }

    /// Label for the main button: Start/Pause, or the primary decision while waiting at zero.
    var primaryActionTitle: String {
        guard let pending = pendingCompletion else { return isRunning ? "Pause" : "Start" }
        if pending.sessionType == .work {
            return pending.nextSessionType == .longBreak ? "Long Break" : "Break"
        }
        return "Work"
    }

    var skipActionTitle: String {
        pendingCompletion?.sessionType == .work ? "Skip Break" : "Skip"
    }

    // MARK: - Controls

    /// Start/pause; while waiting at zero it performs the primary decision instead.
    func toggleTimer() {
        if let pending = pendingCompletion {
            if pending.sessionType == .work { takeBreak(pending.id) } else { startWork(pending.id) }
            return
        }
        isRunning ? pause() : start()
    }

    func start() {
        isPausedForIdle = false
        engine.start(at: environment.now())
        sync()
    }

    func pause() {
        isPausedForIdle = false
        tick()
        engine.pause(at: environment.now())
        sync()
    }

    func reset() {
        isPausedForIdle = false
        engine.reset()
        alarmPlayer.stop()
        sync()
    }

    func skip() {
        isPausedForIdle = false
        tick()
        engine.skip(at: environment.now())
        sync()
    }

    /// Starts the long-break count over; statistics and the current session are untouched.
    func resetCycle() {
        engine.resetCycle()
        sync()
    }

    /// Writes the current session to disk; also called when the app quits.
    func saveSession() {
        SavedSession(
            engine: engine.snapshot(monotonicNow: environment.now(), wallNow: environment.wallNow()),
            statsEntryID: statsRecorder.currentEntryID
        ).save(to: defaults)
        savedEngine = engine
    }

    // MARK: - Decisions at zero

    func takeBreak(_ completionID: Int) {
        decide { $0.takeBreak(at: $1, completionID: completionID) }
    }

    func skipBreak(_ completionID: Int) {
        decide { $0.skipBreak(at: $1, completionID: completionID) }
    }

    func startWork(_ completionID: Int) {
        decide { $0.startWork(at: $1, completionID: completionID) }
    }

    func extend(_ completionID: Int, minutes: Int) {
        decide { $0.extend(byMinutes: minutes, at: $1, completionID: completionID) }
    }

    private func decide(_ action: (inout PomodoroTimerEngine, TimeInterval) -> Bool) {
        guard action(&engine, environment.now()) else { return }
        alarmPlayer.stop()
        sync()
    }

    /// Closes the completion panel without deciding: the alarm stops, the timer keeps waiting
    /// at zero and statistics are untouched. Ignores stale completion IDs.
    func dismissCompletionPanel(_ completionID: Int) {
        guard pendingCompletion?.id == completionID else { return }
        alarmPlayer.stop()
        syncAlarmState()
        if dismissedCompletionID != completionID { dismissedCompletionID = completionID }
    }

    // MARK: - Alarms

    func previewAlarm(_ settings: AlarmSettings) {
        alarmPlayer.play(settings)
        syncAlarmState()
    }

    /// Stops a repeating alarm while the decision stays pending.
    func silenceAlarm() {
        alarmPlayer.stop()
        syncAlarmState()
    }

    func importSound(from url: URL) throws -> CustomSound {
        let sound = try soundLibrary.importSound(from: url)
        customSounds = soundLibrary.customSounds()
        return sound
    }

    func removeCustomSound(_ sound: CustomSound) {
        try? soundLibrary.removeCustomSound(fileName: sound.fileName)
        customSounds = soundLibrary.customSounds()
        if workAlarm.sound == sound.alarmSound { workAlarm.sound = AlarmSettings.defaultWork.sound }
        if breakAlarm.sound == sound.alarmSound { breakAlarm.sound = AlarmSettings.defaultBreak.sound }
    }

    // MARK: - Ticking

    /// Catches up with the clock now instead of on the next tick; also used by tests.
    func refresh() {
        tick()
        sync()
    }

    private func tick() {
        let events = engine.tick(at: environment.now())
        guard !events.isEmpty else { return }
        for event in events {
            statsRecorder.handle(event, taskLabel: taskLabel)
            if case .completed(let completion) = event { announce(completion) }
        }
    }

    private func announce(_ completion: SessionCompletion) {
        // Auto-advanced sessions have nothing to acknowledge, so they never repeat.
        alarmPlayer.play(
            completion.sessionType == .work ? workAlarm : breakAlarm,
            repeating: repeatAlarmUntilAcknowledged && !completion.autoAdvanced
        )
    }

    private func syncAlarmState() {
        if isAlarmRepeating != alarmPlayer.isRepeating { isAlarmRepeating = alarmPlayer.isRepeating }
    }

    /// Copies engine state into published properties (only when changed) and starts/stops the ticker.
    private func sync() {
        let now = environment.now()
        let remaining = engine.displaySeconds(at: now)
        let total = Int(engine.totalDuration.rounded())
        if countdown.timeRemaining != remaining { countdown.timeRemaining = remaining }
        if countdown.sessionStartDuration != total { countdown.sessionStartDuration = total }
        if isRunning != engine.isRunning { isRunning = engine.isRunning }
        if sessionType != engine.sessionType { sessionType = engine.sessionType }
        if cycleProgress != engine.cycleProgress { cycleProgress = engine.cycleProgress }
        let today = stats.todaySessions
        if todaySessions != today { todaySessions = today }
        if pendingCompletion != engine.pendingCompletion { pendingCompletion = engine.pendingCompletion }
        // Publish the new pending state before clearing dismissal to keep the old panel hidden.
        if let dismissed = dismissedCompletionID, engine.pendingCompletion?.id != dismissed {
            dismissedCompletionID = nil
        }
        // Any decision acknowledges a repeating alarm.
        if engine.pendingCompletion == nil && alarmPlayer.isRepeating { alarmPlayer.stop() }
        syncAlarmState()
        if engine != savedEngine { saveSession() }

        scheduleTick(at: engine.nextDisplayChange(after: now))
        updateIdleMonitor()
    }

    /// Wakes once per displayed second, just as it changes, instead of polling the clock;
    /// nothing is scheduled while paused, stopped or waiting at zero.
    private func scheduleTick(at target: TimeInterval?) {
        guard target != tickTarget else { return }
        tickTimer?.invalidate()
        tickTimer = nil
        tickTarget = target
        guard let target else { return }
        // A few milliseconds late, so the new second is already due when the timer fires.
        let delay = max(0, target - environment.now()) / environment.clockRate + 0.005
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.tickTimer = nil
            self.tickTarget = nil
            self.tick()
            self.sync()
        }
        // Firing up to 50 ms late is invisible and lets macOS coalesce the wakeup with others.
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
    }

    /// Clamps a numeric setting into range. Assigning a `@Published` property inside its own
    /// `didSet` runs the observer again, so this assigns only when the value is out of range and
    /// returns false to tell the caller that the nested call has already finished the update.
    private func clamp(_ setting: ReferenceWritableKeyPath<TimerViewModel, Int>, to range: ClosedRange<Int>) -> Bool {
        let clamped = NumericInput.clamp(self[keyPath: setting], to: range)
        guard clamped != self[keyPath: setting] else { return true }
        self[keyPath: setting] = clamped
        return false
    }

    private func applyDurations() {
        engine.updateDurations(TimerDurations(
            workMinutes: workDuration,
            shortBreakMinutes: shortBreakDuration,
            longBreakMinutes: longBreakDuration,
            sessionsBeforeLongBreak: sessionsBeforeLongBreak
        ))
        sync()
    }

    // MARK: - Sleep / wake

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Nobody works while the Mac sleeps: pause focus time. Breaks keep running.
            guard let self, self.engine.isRunning, self.engine.sessionType == .work else { return }
            self.pause()
        })
        workspaceObservers.append(center.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // A break that ended during sleep completes now, exactly once.
            self?.refresh()
        })
    }

    // MARK: - Idle detection (work sessions only)

    private func updateIdleMonitor() {
        let needed = idleDetectionEnabled && engine.sessionType == .work && (engine.isRunning || isPausedForIdle)
        if !needed && isPausedForIdle && engine.sessionType != .work { isPausedForIdle = false }
        if needed {
            if idleTimer == nil { scheduleIdleCheck() }
        } else {
            cancelIdleCheck()
        }
    }

    /// Checks again when the threshold could first be crossed, rather than every few seconds;
    /// while paused for idle it checks every few seconds to notice the user's return.
    private func scheduleIdleCheck() {
        let threshold = TimeInterval(idlePauseThreshold * 60)
        let delay = isPausedForIdle ? IdlePolicy.resumeThreshold
            : max(IdlePolicy.resumeThreshold, threshold - environment.idleSeconds())
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in self?.checkIdle() }
        timer.tolerance = min(1, delay / 10)
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
        idleCheckDelay = delay
    }

    private func cancelIdleCheck() {
        idleTimer?.invalidate()
        idleTimer = nil
        idleCheckDelay = nil
    }

    /// Runs when the idle threshold could have been crossed (see `scheduleIdleCheck`); internal so tests can drive it.
    func checkIdle() {
        // The sync below schedules the next check from the state this one leaves.
        cancelIdleCheck()
        let idleSecs = environment.idleSeconds()
        // Catch up first: work that has just ended may already have auto-started its break,
        // and idle detection must judge (and never pause) that break, not the finished work.
        tick()

        let action = IdlePolicy.evaluate(
            enabled: idleDetectionEnabled,
            sessionType: engine.sessionType,
            isRunning: engine.isRunning,
            isPausedForIdle: isPausedForIdle,
            idleSeconds: idleSecs,
            thresholdSeconds: TimeInterval(idlePauseThreshold * 60)
        )
        switch action {
        case .pause:
            engine.pause(at: environment.now())
            isPausedForIdle = !engine.isRunning
            sync()
        case .resume:
            start()
        case .none:
            sync()
        }
    }
}
