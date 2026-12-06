import CoreGraphics
import XCTest
@testable import PomodoroCore

final class PopoverPlacementTests: XCTestCase {
    // A 1440×900 primary display with a 24 pt menu bar.
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let visible = CGRect(x: 0, y: 70, width: 1440, height: 806)
    private let anchor = CGRect(x: 1200, y: 876, width: 58, height: 24)
    private let size = CGSize(width: 300, height: 352)

    func testPopoverHangingFromTheButtonIsLeftAlone() {
        let shown = CGRect(x: anchor.midX - size.width / 2, y: anchor.minY - size.height,
                           width: size.width, height: size.height)

        XCTAssertFalse(PopoverPlacement.isMisplaced(shown, below: anchor, screenFrame: screen))
        XCTAssertEqual(PopoverPlacement.frame(shown, below: anchor, visibleFrame: visible), shown)
    }

    /// The regression: shown at 0×0 below the button, then grown upwards to its content's size.
    func testPopoverGrownUpwardsFromAnEmptyPopoverIsMovedBelowTheButton() {
        let grown = CGRect(x: anchor.midX - size.width / 2, y: anchor.minY, width: size.width, height: size.height)

        XCTAssertTrue(PopoverPlacement.isMisplaced(grown, below: anchor, screenFrame: screen))
        let fixed = PopoverPlacement.frame(grown, below: anchor, visibleFrame: visible)
        XCTAssertEqual(fixed, CGRect(x: grown.minX, y: 524, width: 300, height: 352))
        XCTAssertEqual(fixed.maxY, anchor.minY)
        XCTAssertTrue(screen.contains(fixed))
    }

    func testPopoverOpenedAboveTheButtonIsMisplaced() {
        let above = CGRect(x: 1079, y: anchor.maxY, width: size.width, height: size.height)
        XCTAssertTrue(PopoverPlacement.isMisplaced(above, below: anchor, screenFrame: screen))
    }

    /// A display above and to the left of the primary one, with negative x coordinates.
    func testSecondaryDisplayWithNegativeCoordinates() {
        let secondary = CGRect(x: -1920, y: 900, width: 1920, height: 1080)
        let secondaryVisible = CGRect(x: -1920, y: 900, width: 1920, height: 1056)
        let button = CGRect(x: -400, y: 1956, width: 58, height: 24)
        let grown = CGRect(x: -521, y: 1956, width: size.width, height: size.height)

        XCTAssertTrue(PopoverPlacement.isMisplaced(grown, below: button, screenFrame: secondary))
        let fixed = PopoverPlacement.frame(grown, below: button, visibleFrame: secondaryVisible)
        XCTAssertEqual(fixed, CGRect(x: -521, y: 1604, width: 300, height: 352))
        XCTAssertTrue(secondary.contains(fixed))
        // Correct on the secondary display, though its frame lies far above the primary one.
        XCTAssertFalse(PopoverPlacement.isMisplaced(fixed, below: button, screenFrame: secondary))
    }

    /// A notched display has a taller menu bar; the popover hangs from the button, not a fixed offset.
    func testTallerMenuBarOnANotchedDisplay() {
        let notched = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notchedVisible = CGRect(x: 0, y: 0, width: 1512, height: 945)
        let button = CGRect(x: 1100, y: 945, width: 58, height: 37)
        let grown = CGRect(x: 979, y: 945, width: size.width, height: size.height)

        let fixed = PopoverPlacement.frame(grown, below: button, visibleFrame: notchedVisible)
        XCTAssertEqual(fixed.maxY, 945)
        XCTAssertFalse(PopoverPlacement.isMisplaced(fixed, below: button, screenFrame: notched))
    }

    /// With the menu bar hidden until hovered, the visible frame reaches the top of the screen.
    func testAutoHiddenMenuBarUsesTheButtonsBottomEdge() {
        let fullVisible = CGRect(x: 0, y: 70, width: 1440, height: 830)
        let grown = CGRect(x: 1079, y: anchor.minY, width: size.width, height: size.height)

        XCTAssertEqual(PopoverPlacement.frame(grown, below: anchor, visibleFrame: fullVisible).maxY, anchor.minY)
    }

    func testPopoverPastTheScreenEdgeIsPulledBackInside() {
        let edgeButton = CGRect(x: 1400, y: 876, width: 40, height: 24)
        let grown = CGRect(x: 1270, y: 876, width: size.width, height: size.height)

        let fixed = PopoverPlacement.frame(grown, below: edgeButton, visibleFrame: visible)
        XCTAssertEqual(fixed.maxX, visible.maxX)
        XCTAssertEqual(fixed.maxY, edgeButton.minY)

        let leftButton = CGRect(x: 0, y: 876, width: 40, height: 24)
        let leftGrown = CGRect(x: -130, y: 876, width: size.width, height: size.height)
        XCTAssertEqual(PopoverPlacement.frame(leftGrown, below: leftButton, visibleFrame: visible).minX, visible.minX)
    }

    /// On a screen too short for it, the popover keeps its top, and its controls, in view.
    func testPopoverTallerThanTheSpaceBelowKeepsItsTopOnScreen() {
        let small = CGRect(x: 0, y: 0, width: 800, height: 300)
        let smallVisible = CGRect(x: 0, y: 0, width: 800, height: 276)
        let button = CGRect(x: 600, y: 276, width: 58, height: 24)
        let grown = CGRect(x: 479, y: 276, width: size.width, height: size.height)

        let fixed = PopoverPlacement.frame(grown, below: button, visibleFrame: smallVisible)
        XCTAssertEqual(fixed.maxY, 276)
        XCTAssertEqual(fixed.size, size)
        XCTAssertFalse(PopoverPlacement.isMisplaced(fixed, below: button, screenFrame: small))
    }
}
