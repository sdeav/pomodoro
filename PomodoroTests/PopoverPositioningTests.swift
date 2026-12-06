import XCTest
import AppKit
import SwiftUI
import PomodoroCore
@testable import Pomodoro

final class PopoverPositioningTests: XCTestCase {
    private var h: TestHarness!

    override func setUp() {
        h = TestHarness()
    }

    override func tearDown() {
        h.tearDown()
    }

    /// The regression: content built just before showing reported 0×0, so the popover was placed
    /// empty and then grew upwards past the top of the screen.
    func testPopoverContentKnowsItsSizeBeforeItIsShown() {
        let content = AppDelegate.makePopoverContent(ContentView().environmentObject(h.makeViewModel()))

        XCTAssertEqual(content.preferredContentSize.width, 300)
        XCTAssertGreaterThan(content.preferredContentSize.height, 100)
        XCTAssertNil(content.view.window)

        let popover = NSPopover()
        popover.contentSize = content.preferredContentSize
        popover.contentViewController = content
        XCTAssertEqual(popover.contentSize, content.preferredContentSize)
    }

    func testPopoverSizeIsTheSameForEveryAppearance() {
        let viewModel = h.makeViewModel()
        let sizes = MenuBarAppearance.allCases.map { appearance -> CGSize in
            viewModel.menuBarAppearance = appearance
            return AppDelegate.makePopoverContent(ContentView().environmentObject(viewModel)).preferredContentSize
        }
        XCTAssertEqual(Set(sizes.map(\.width)), [300])
        XCTAssertEqual(Set(sizes.map(\.height)).count, 1)
    }

    func testViewWithoutAWindowHasNoScreenRect() {
        XCTAssertNil(AppDelegate.screenRect(of: NSButton()))
    }

    /// A status-bar-like window on a display left of and above the primary one, holding a button
    /// as long as each appearance's status item, inside a flipped container like the status bar's.
    func testButtonBoundsConvertToScreenCoordinatesForEveryAppearance() throws {
        let barFrame = NSRect(x: -1920, y: 1956, width: 1920, height: 24)
        let window = NSWindow(contentRect: barFrame, styleMask: .borderless, backing: .buffered, defer: true)
        defer { window.close() }
        window.isReleasedWhenClosed = false
        let container = FlippedView(frame: NSRect(origin: .zero, size: barFrame.size))
        window.contentView = container

        for appearance in MenuBarAppearance.allCases {
            let length = MenuBarStyle(appearance: appearance, taskLabel: "Write report").length
            let button = NSButton(frame: NSRect(x: 1500, y: 0, width: length, height: 24))
            container.addSubview(button)
            defer { button.removeFromSuperview() }

            let anchor = try XCTUnwrap(AppDelegate.screenRect(of: button))
            XCTAssertEqual(anchor, CGRect(x: -420, y: 1956, width: length, height: 24), "\(appearance)")

            // A popover that grew upwards from below this button is put back under it, centred.
            let size = CGSize(width: 300, height: 352)
            let grown = CGRect(x: anchor.midX - size.width / 2, y: anchor.minY, width: size.width, height: size.height)
            let screen = CGRect(x: -1920, y: 900, width: 1920, height: 1080)
            let visible = CGRect(x: -1920, y: 900, width: 1920, height: 1056)
            XCTAssertTrue(PopoverPlacement.isMisplaced(grown, below: anchor, screenFrame: screen))
            let fixed = PopoverPlacement.frame(grown, below: anchor, visibleFrame: visible)
            XCTAssertEqual(fixed.maxY, anchor.minY, "\(appearance)")
            XCTAssertEqual(fixed.midX, anchor.midX, accuracy: 0.001, "\(appearance)")
            XCTAssertTrue(screen.contains(fixed), "\(appearance)")
        }
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
