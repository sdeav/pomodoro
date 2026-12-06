import CoreGraphics
import XCTest
import PomodoroCore

final class PanelPlacementTests: XCTestCase {
    private let primary = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let secondary = CGRect(x: -1280, y: 250, width: 1280, height: 1024)

    func testPrimaryDisplayIgnoresMouseAndActiveDisplayFollowsIt() {
        let frames = [primary, secondary]
        let mouseOnSecondary = CGPoint(x: -900, y: 400)

        XCTAssertEqual(PanelPlacement.screenIndex(for: .primary, mouseLocation: mouseOnSecondary, screenFrames: frames), 0)
        XCTAssertEqual(PanelPlacement.screenIndex(for: .active, mouseLocation: mouseOnSecondary, screenFrames: frames), 1)
        XCTAssertEqual(PanelPlacement.screenIndex(for: .active, mouseLocation: CGPoint(x: 800, y: 200), screenFrames: frames), 0)
    }

    func testActiveDisplayFallsBackToPrimaryWhenMouseIsOutsideAllScreens() {
        let mouseInGap = CGPoint(x: -500, y: 100)
        XCTAssertEqual(PanelPlacement.screenIndex(for: .active, mouseLocation: mouseInGap, screenFrames: [primary, secondary]), 0)
        for display in PanelDisplay.allCases {
            XCTAssertNil(PanelPlacement.screenIndex(for: display, mouseLocation: mouseInGap, screenFrames: []))
        }
    }

    func testOriginUsesTopCenterOfTheChosenVisibleFrame() throws {
        let frames = [primary, secondary]
        let visibleFrames = [
            CGRect(x: 0, y: 40, width: 1440, height: 836),
            CGRect(x: -1260, y: 250, width: 1260, height: 1000),
        ]
        let mouse = CGPoint(x: -900, y: 400)
        let size = CGSize(width: 437, height: 184)
        let primaryIndex = try XCTUnwrap(PanelPlacement.screenIndex(for: .primary, mouseLocation: mouse, screenFrames: frames))
        let activeIndex = try XCTUnwrap(PanelPlacement.screenIndex(for: .active, mouseLocation: mouse, screenFrames: frames))

        XCTAssertEqual(PanelPlacement.origin(for: size, in: visibleFrames[primaryIndex]), CGPoint(x: 502, y: 680))
        XCTAssertEqual(PanelPlacement.origin(for: size, in: visibleFrames[activeIndex]), CGPoint(x: -849, y: 1054))
    }

    func testOversizedPanelOriginIsClampedToVisibleFrame() {
        let visibleFrame = CGRect(x: -400, y: 300, width: 400, height: 200)
        let size = CGSize(width: 437, height: 240)

        XCTAssertEqual(PanelPlacement.origin(for: size, in: visibleFrame), visibleFrame.origin)
    }
}
