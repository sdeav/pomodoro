import AppKit
import SwiftUI
import Combine
import PomodoroCore

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    let viewModel = TimerViewModel()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var cancellable: AnyCancellable?
    private var buttonUpdatePending = false
    private var labelView: MenuBarLabelView!
    /// What the label view's style was built from.
    private var styleSource: (appearance: MenuBarAppearance, taskLabel: String?, countdownLength: Int) = (.default, nil, 0)
    private var completionPanel: CompletionPanelController?
    /// While the displays sleep or another user's session is on screen nobody sees the menu bar,
    /// so the title is left as it is and brought up to date when it can be seen again.
    private var screensAsleep = false
    private var sessionInactive = false
    private var workspaceObservers: [NSObjectProtocol] = []

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    /// Opening the app again (Finder, Spotlight, a login item) shows the popover, since there is no window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag, popover?.isShown == false { togglePopover(nil) }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        viewModel.saveSession()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Hosting unit tests: run in the background so a test run never takes focus.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            NSApp.setActivationPolicy(.prohibited)
        }
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        completionPanel = CompletionPanelController(viewModel: viewModel)

        // The countdown keeps one width for its entire segment.
        let style = menuBarStyle(countdownLength: menuBarCountdownLength)
        statusItem = NSStatusBar.system.statusItem(withLength: style.length)
        labelView = MenuBarLabelView(style: style)
        if let button = statusItem.button {
            button.action = #selector(handleStatusItemClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.title = ""
            labelView.frame = button.bounds
            button.addSubview(labelView)
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self

        HotkeyManager.shared.onToggle = { [weak self] in self?.viewModel.toggleTimer() }
        HotkeyManager.shared.onSkip   = { [weak self] in self?.viewModel.skip() }
        if viewModel.hotkeysEnabled { HotkeyManager.shared.register() }

        // objectWillChange fires before the new values land, so read them on the next turn;
        // several changes in one turn (a tick or an action) share a single update.
        cancellable = viewModel.objectWillChange
            .merge(with: viewModel.countdown.objectWillChange)
            .sink { [weak self] _ in
                guard let self, !self.buttonUpdatePending else { return }
                self.buttonUpdatePending = true
                DispatchQueue.main.async {
                    self.buttonUpdatePending = false
                    self.updateButton()
                }
            }

        observeMenuBarVisibility()
        updateButton()
    }

    /// Redrawing the status item is most of what a running timer costs; ticks continue regardless,
    /// so deadlines, alarms and completion panels are unaffected.
    private func observeMenuBarVisibility() {
        let center = NSWorkspace.shared.notificationCenter
        let changes: [(Notification.Name, ReferenceWritableKeyPath<AppDelegate, Bool>, Bool)] = [
            (NSWorkspace.screensDidSleepNotification, \.screensAsleep, true),
            (NSWorkspace.screensDidWakeNotification, \.screensAsleep, false),
            (NSWorkspace.sessionDidResignActiveNotification, \.sessionInactive, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, \.sessionInactive, false),
        ]
        workspaceObservers = changes.map { name, flag, value in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self[keyPath: flag] = value
                self.updateButton()
            }
        }
    }

    /// The task label the menu bar shows, before truncation; nil when it shows none.
    private var menuBarTaskLabel: String? {
        let label = viewModel.taskLabel
        return viewModel.showTaskLabelInMenuBar && !label.isEmpty ? label : nil
    }

    private var menuBarCountdownLength: Int {
        MenuBarStyle.countdownLength(for: max(viewModel.countdownSegmentSeconds, viewModel.countdown.timeRemaining))
    }

    private func menuBarStyle(countdownLength: Int) -> MenuBarStyle {
        styleSource = (viewModel.menuBarAppearance, menuBarTaskLabel, countdownLength)
        return MenuBarStyle(appearance: styleSource.appearance, taskLabel: styleSource.taskLabel,
                            countdownLength: countdownLength)
    }

    private func updateButton() {
        guard let button = statusItem?.button, !screensAsleep, !sessionInactive else { return }
        let countdownLength = menuBarCountdownLength
        // A tick normally reuses the style, including when an extended countdown drops below 100 minutes.
        if viewModel.menuBarAppearance != styleSource.appearance || menuBarTaskLabel != styleSource.taskLabel
            || countdownLength != styleSource.countdownLength {
            let style = menuBarStyle(countdownLength: countdownLength)
            labelView.style = style
            statusItem.length = style.length
        }
        let style = labelView.style

        let countdown = viewModel.countdown
        let title = MenuBarTitle(
            tint: MenuBarTint(sessionType: viewModel.sessionType, isRunning: viewModel.isRunning),
            // The dot shows only while a session is under way.
            dot: viewModel.isRunning ? .running : countdown.progress > 0 ? .paused : .hidden,
            sessionType: viewModel.sessionType,
            seconds: countdown.timeRemaining,
            taskLabel: style.taskLabel
        )
        guard title != labelView.title else { return }
        let text = Countdown.format(title.seconds)
        labelView.show(title, countdown: text)
        button.setAccessibilityTitle(title.taskLabel.map { text + "  " + $0 } ?? text)
    }

    @objc private func handleStatusItemClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            // Built for each showing and released on close, so a closed popover never updates on a tick.
            let content = Self.makePopoverContent(ContentView().environmentObject(viewModel))
            popover.contentSize = content.preferredContentSize
            popover.contentViewController = content
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            if let popoverWindow = popover.contentViewController?.view.window {
                popoverWindow.level = .popUpMenu
                popoverWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            }
            keepPopoverBelowButton()
            if let popoverWindow = content.view.window {
                popoverWindow.makeKey()
                // Start at the window itself so Tab can enter the existing key-view loop.
                popoverWindow.makeFirstResponder(nil)
            }
        }
    }

    /// A hosting controller reports no size until its first layout, which comes after the popover
    /// is shown: AppKit placed an empty popover below the button, then its window grew upwards from
    /// that origin and the top ended up above the screen. Measured here, the popover opens at its
    /// final size, and later size changes reach it as a preferred size it resizes to in place.
    static func makePopoverContent<Content: View>(_ rootView: Content) -> NSHostingController<Content> {
        let controller = NSHostingController(rootView: rootView)
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    /// The view's bounds in screen coordinates (y up), on whichever display shows it.
    static func screenRect(of view: NSView) -> CGRect? {
        guard let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    /// Moves the popover back below the button if it still ended up above it or off its screen.
    private func keepPopoverBelowButton() {
        guard let button = statusItem?.button, let anchor = Self.screenRect(of: button),
              let popoverWindow = popover.contentViewController?.view.window else { return }
        let screens = NSScreen.screens
        let midpoint = CGPoint(x: anchor.midX, y: anchor.midY)
        guard let screen = button.window?.screen
                ?? PanelPlacement.screenIndex(containing: midpoint, screenFrames: screens.map(\.frame)).map({ screens[$0] }),
              PopoverPlacement.isMisplaced(popoverWindow.frame, below: anchor, screenFrame: screen.frame) else { return }
        popoverWindow.setFrame(
            PopoverPlacement.frame(popoverWindow.frame, below: anchor, visibleFrame: screen.visibleFrame),
            display: true
        )
    }

    /// The content's first layout lands during the show animation; checked again once it ends.
    func popoverDidShow(_ notification: Notification) {
        keepPopoverBelowButton()
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    private func showContextMenu() {
        if popover.isShown { popover.performClose(nil) }

        let menu = NSMenu()

        let toggleItem = NSMenuItem(
            title: viewModel.primaryActionTitle,
            action: #selector(menuToggle),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        let skipItem = NSMenuItem(title: viewModel.skipActionTitle, action: #selector(menuSkip), keyEquivalent: "")
        skipItem.target = self
        menu.addItem(skipItem)

        let resetItem = NSMenuItem(title: "Reset", action: #selector(menuReset), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let cycleItem = NSMenuItem(title: "Reset Long-Break Cycle", action: #selector(menuResetCycle), keyEquivalent: "")
        cycleItem.target = self
        menu.addItem(cycleItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(menuSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Pomodoro", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        menu.addItem(quitItem)

        menu.delegate = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
    }

    func menuDidClose(_ menu: NSMenu) {
        statusItem.menu = nil
    }

    @objc private func menuToggle()   { viewModel.toggleTimer() }
    @objc private func menuSkip()     { viewModel.skip() }
    @objc private func menuReset()    { viewModel.reset() }
    @objc private func menuResetCycle() { viewModel.resetCycle() }
    @objc private func menuSettings() { SettingsWindowController.shared.open(viewModel: viewModel) }
}
