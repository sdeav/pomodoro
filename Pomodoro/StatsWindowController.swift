import AppKit
import SwiftUI

final class StatsWindowController: NSObject, NSWindowDelegate {
    static let shared = StatsWindowController()

    private let present: (NSWindow) -> Void
    private var window: NSWindow?

    init(present: @escaping (NSWindow) -> Void = { window in
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }) {
        self.present = present
    }

    func open() {
        if let w = window, w.isVisible {
            present(w)
            return
        }
        let w = NSWindow(
            contentRect: .zero,
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        w.title = "Stats"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = NSHostingView(rootView: StatsView())
        w.center()
        window = w
        present(w)
        w.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        window.delegate = nil
        window.contentView = nil
        self.window = nil
    }
}
