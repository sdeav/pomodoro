import CoreGraphics

/// Where the status item's popover belongs: hanging from the bottom of the menu bar button,
/// inside the screen that shows that button. All rects are AppKit screen coordinates (y up).
public enum PopoverPlacement {
    /// A popover shown below `anchor` has its top at the anchor's bottom edge. One whose top
    /// reaches past the anchor's top, or past the top of its screen, has opened upwards or grown
    /// upwards after it was placed, and part of it is hidden behind or above the menu bar.
    /// AppKit already keeps a popover's sides on screen, so only the top is checked.
    public static func isMisplaced(_ frame: CGRect, below anchor: CGRect, screenFrame: CGRect) -> Bool {
        frame.maxY > anchor.maxY || frame.maxY > screenFrame.maxY
    }

    /// The same size, moved so its top meets the anchor's bottom edge and it stays horizontally
    /// inside the visible frame. A popover taller than the space below keeps its top on screen.
    public static func frame(_ frame: CGRect, below anchor: CGRect, visibleFrame: CGRect) -> CGRect {
        let top = min(anchor.minY, visibleFrame.maxY)
        let x = min(max(frame.minX, visibleFrame.minX), max(visibleFrame.minX, visibleFrame.maxX - frame.width))
        return CGRect(x: x, y: top - frame.height, width: frame.width, height: frame.height)
    }
}
