import AppKit
import PomodoroCore

/// Everything the menu bar title shows. Comparing it first means a change that leaves the title
/// as it is (stats, settings, alarms) draws nothing and causes no relayout.
struct MenuBarTitle: Equatable {
    enum Dot { case hidden, running, paused }
    var tint: MenuBarTint
    var dot: Dot
    var sessionType: SessionType
    var seconds: Int
    var taskLabel: String?
}

/// Colors for the three appearances. Text drawn straight on the menu bar is darker in a light
/// menu bar and lighter in a dark one; text on a colored background is white, and on the gray
/// one follows the appearance. Each pair keeps a contrast of at least 4.5:1.
enum MenuBarPalette {
    static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light }
    }

    private static func rgb(_ hex: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    static let workText = dynamic(light: rgb(0xD70015), dark: rgb(0xFF6961))
    static let restText = dynamic(light: rgb(0x1F7A35), dark: rgb(0x30DB5B))
    static let idleText = dynamic(light: rgb(0x6C6C70), dark: rgb(0xAEAEB2))

    static let workBackground = rgb(0xD70015)
    static let restBackground = rgb(0x1F7A35)
    static let idleBackground = dynamic(light: rgb(0xD1D1D6), dark: rgb(0x48484A))
    static let idleTextOnBackground = dynamic(light: rgb(0x1D1D1F), dark: .white)

    static func text(_ tint: MenuBarTint) -> NSColor {
        switch tint {
        case .work: return workText
        case .rest: return restText
        case .idle: return idleText
        }
    }

    static func background(_ tint: MenuBarTint) -> NSColor {
        switch tint {
        case .work: return workBackground
        case .rest: return restBackground
        case .idle: return idleBackground
        }
    }

    static func textOnBackground(_ tint: MenuBarTint) -> NSColor {
        tint == .idle ? idleTextOnBackground : .white
    }

    /// The dot keeps its original colors: a long break is teal, and a paused session's dot is faded.
    static func dot(_ type: SessionType) -> NSColor {
        switch type {
        case .work:       return .systemRed
        case .shortBreak: return .systemGreen
        case .longBreak:  return .systemTeal
        }
    }
}

/// Fonts, attributes and widths for one appearance, task label and countdown capacity.
struct MenuBarStyle: Equatable {
    static let countdownFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .bold)
    static let dotFont = NSFont.systemFont(ofSize: 9, weight: .bold)
    static let taskLabelFont = NSFont.systemFont(ofSize: 11, weight: .regular)

    /// Space between the colored background's edges and the countdown.
    static let backgroundPadding: CGFloat = 3
    static let backgroundCornerRadius: CGFloat = 4
    static let taskLabelGap: CGFloat = 6
    static let dotBaselineOffset: CGFloat = 1.5
    static let dot = "●"

    static func width(_ string: String, font: NSFont) -> CGFloat {
        (string as NSString).size(withAttributes: [.font: font]).width
    }

    /// The dot and the space after it, kept even while the dot is hidden.
    static let dotWidth = ceil(width(dot, font: dotFont)) + 1
    /// Widths of "00:00" and "000:00", to center a countdown without measuring it.
    private static let countdownWidthsByLength: [Int: CGFloat] = Dictionary(
        uniqueKeysWithValues: (5...CountdownFormat.widestTemplate.count).map {
            ($0, width(String(repeating: "0", count: $0 - 3) + ":00", font: countdownFont))
        }
    )

    static func textWidth(ofCountdown text: String) -> CGFloat {
        countdownWidthsByLength[text.count] ?? width(text, font: countdownFont)
    }

    static func countdownLength(for seconds: Int) -> Int {
        if seconds < 100 * 60 { return 5 }
        if seconds < 1_000 * 60 { return 6 }
        return CountdownFormat.string(seconds).count
    }

    static func truncated(_ label: String) -> String {
        label.count > 20 ? String(label.prefix(19)) + "…" : label
    }

    let appearance: MenuBarAppearance
    /// Already truncated.
    let taskLabel: String?
    let taskLabelWidth: CGFloat
    let countdownWidth: CGFloat

    init(appearance: MenuBarAppearance, taskLabel: String?, countdownLength: Int = 5) {
        self.appearance = appearance
        self.taskLabel = taskLabel.map(Self.truncated)
        taskLabelWidth = self.taskLabel.map { ceil(Self.width($0, font: Self.taskLabelFont)) } ?? 0
        countdownWidth = ceil(Self.countdownWidthsByLength[countdownLength]
            ?? Self.width(String(repeating: "0", count: countdownLength - 3) + ":00", font: Self.countdownFont))
    }

    /// The countdown's box, with its dot or background, from the content's leading edge.
    var countdownBoxWidth: CGFloat {
        switch appearance {
        case .coloredCountdown:  return countdownWidth
        case .coloredBackground: return countdownWidth + 2 * Self.backgroundPadding
        case .coloredDot:        return Self.dotWidth + countdownWidth
        }
    }

    var contentWidth: CGFloat {
        countdownBoxWidth + (taskLabel == nil ? 0 : Self.taskLabelGap + taskLabelWidth)
    }

    /// Request only the custom content width; AppKit handles spacing between menu bar items.
    var length: CGFloat { contentWidth }

    // Attributes are built once per color and reused for every tick.
    private static func attributes(_ font: NSFont, _ color: NSColor) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: color]
    }
    static let coloredCountdownAttributes: [MenuBarTint: [NSAttributedString.Key: Any]] = [
        .work: attributes(countdownFont, MenuBarPalette.text(.work)),
        .rest: attributes(countdownFont, MenuBarPalette.text(.rest)),
        .idle: attributes(countdownFont, MenuBarPalette.text(.idle)),
    ]
    static let onBackgroundAttributes: [MenuBarTint: [NSAttributedString.Key: Any]] = [
        .work: attributes(countdownFont, MenuBarPalette.textOnBackground(.work)),
        .rest: attributes(countdownFont, MenuBarPalette.textOnBackground(.rest)),
        .idle: attributes(countdownFont, MenuBarPalette.textOnBackground(.idle)),
    ]
    static let neutralCountdownAttributes = attributes(countdownFont, .labelColor)
    static let taskLabelAttributes = attributes(taskLabelFont, .secondaryLabelColor)
    static let dotAttributes: [SessionType: (running: [NSAttributedString.Key: Any], paused: [NSAttributedString.Key: Any])] =
        Dictionary(uniqueKeysWithValues: SessionType.allCases.map { type in
            let color = MenuBarPalette.dot(type)
            return (type, (attributes(dotFont, color), attributes(dotFont, color.withAlphaComponent(0.45))))
        })

    static func == (lhs: MenuBarStyle, rhs: MenuBarStyle) -> Bool {
        lhs.appearance == rhs.appearance && lhs.taskLabel == rhs.taskLabel && lhs.countdownWidth == rhs.countdownWidth
    }
}

/// Draws the title inside the status item's button in place of the button's own title, so the
/// countdown keeps one width and can sit on a rounded background without an image. It draws only
/// when the title, style or appearance changes; clicks pass through to the button.
final class MenuBarLabelView: NSView {
    var style: MenuBarStyle {
        didSet { if style != oldValue { needsDisplay = true } }
    }
    private(set) var title: MenuBarTitle?
    private var countdownText = ""

    init(style: MenuBarStyle) {
        self.style = style
        super.init(frame: .zero)
        autoresizingMask = [.width, .height]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ title: MenuBarTitle, countdown text: String) {
        guard title != self.title else { return }
        self.title = title
        countdownText = text
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    /// Dynamic colors resolve while drawing, so a light/dark switch only needs a redraw.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let title else { return }
        let style = style
        let font = MenuBarStyle.countdownFont
        let scale = window?.backingScaleFactor ?? 2
        func aligned(_ value: CGFloat) -> CGFloat { (value * scale).rounded() / scale }

        // Without .usesLineFragmentOrigin a string draws with its baseline at the point given.
        let baseline = aligned((bounds.height - font.capHeight) / 2)
        var x = aligned((bounds.width - style.contentWidth) / 2)
        let textWidth = MenuBarStyle.textWidth(ofCountdown: countdownText)

        switch style.appearance {
        case .coloredCountdown:
            draw(countdownText, x: x + aligned((style.countdownWidth - textWidth) / 2), baseline: baseline,
                 attributes: MenuBarStyle.coloredCountdownAttributes[title.tint]!)
        case .coloredBackground:
            let height = min(bounds.height - 4, ceil(font.capHeight) + 8)
            let box = NSRect(x: x, y: aligned((bounds.height - height) / 2), width: style.countdownBoxWidth, height: height)
            MenuBarPalette.background(title.tint).setFill()
            NSBezierPath(roundedRect: box, xRadius: MenuBarStyle.backgroundCornerRadius,
                         yRadius: MenuBarStyle.backgroundCornerRadius).fill()
            draw(countdownText, x: x + aligned((box.width - textWidth) / 2), baseline: baseline,
                 attributes: MenuBarStyle.onBackgroundAttributes[title.tint]!)
        case .coloredDot:
            let start = x + aligned((style.countdownWidth - textWidth) / 2)
            if title.dot != .hidden, let attributes = MenuBarStyle.dotAttributes[title.sessionType] {
                draw(MenuBarStyle.dot, x: start, baseline: baseline + MenuBarStyle.dotBaselineOffset,
                     attributes: title.dot == .running ? attributes.running : attributes.paused)
            }
            draw(countdownText, x: start + MenuBarStyle.dotWidth, baseline: baseline,
                 attributes: MenuBarStyle.neutralCountdownAttributes)
        }
        x += style.countdownBoxWidth

        if let label = style.taskLabel {
            draw(label, x: x + MenuBarStyle.taskLabelGap, baseline: baseline, attributes: MenuBarStyle.taskLabelAttributes)
        }
    }

    private func draw(_ string: String, x: CGFloat, baseline: CGFloat, attributes: [NSAttributedString.Key: Any]) {
        (string as NSString).draw(with: NSRect(x: x, y: baseline, width: bounds.width, height: 0),
                                  options: [], attributes: attributes)
    }
}
