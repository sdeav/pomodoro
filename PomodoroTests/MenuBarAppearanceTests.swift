import XCTest
import AppKit
import PomodoroCore
@testable import Pomodoro

final class MenuBarAppearanceTests: XCTestCase {
    private var h: TestHarness!
    private let appearanceNames: [NSAppearance.Name] = [.aqua, .darkAqua]
    private let tints: [MenuBarTint] = [.work, .rest, .idle]

    override func setUp() {
        h = TestHarness()
    }

    override func tearDown() {
        h.tearDown()
    }

    func testFreshViewModelDefaultsToColoredCountdown() {
        XCTAssertEqual(h.makeViewModel().menuBarAppearance, .coloredCountdown)
    }

    func testEachAppearancePersistsItsRawValueAndSurvivesRelaunch() {
        let viewModel = h.makeViewModel()
        let appearances: [MenuBarAppearance] = [.coloredBackground, .coloredDot, .coloredCountdown]

        for appearance in appearances {
            viewModel.menuBarAppearance = appearance
            XCTAssertEqual(h.defaults.string(forKey: MenuBarAppearance.defaultsKey), appearance.rawValue)
            XCTAssertEqual(h.makeViewModel().menuBarAppearance, appearance)
        }
    }

    func testTextAndBackgroundUseSessionColorFamiliesInBothAppearances() throws {
        let colors = [("text", MenuBarPalette.text), ("background", MenuBarPalette.background)]

        for name in appearanceNames {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            for (role, color) in colors {
                let context = "\(name.rawValue) \(role)"
                let work = try resolved(color(.work), in: appearance)
                XCTAssertGreaterThan(work.redComponent, max(work.greenComponent, work.blueComponent), "\(context) work")

                let rest = try resolved(color(.rest), in: appearance)
                XCTAssertGreaterThan(rest.greenComponent, max(rest.redComponent, rest.blueComponent), "\(context) rest")

                let idle = try resolved(color(.idle), in: appearance)
                let lightest = max(idle.redComponent, idle.greenComponent, idle.blueComponent)
                let darkest = min(idle.redComponent, idle.greenComponent, idle.blueComponent)
                XCTAssertLessThanOrEqual(lightest - darkest, 0.05, "\(context) idle")
            }
        }
    }

    func testTextOnColoredBackgroundMeetsWCAGContrastInBothAppearances() throws {
        for name in appearanceNames {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            for tint in tints {
                let text = try resolved(MenuBarPalette.textOnBackground(tint), in: appearance)
                let background = try resolved(MenuBarPalette.background(tint), in: appearance)
                XCTAssertGreaterThanOrEqual(contrastRatio(text, background), 4.5, "\(name.rawValue) \(tint)")
            }
        }
    }

    func testColoredTextMeetsWCAGContrastAgainstLightAndDarkMenuBars() throws {
        let darkChannel: CGFloat = 30.0 / 255.0
        let darkMenuBar = NSColor(srgbRed: darkChannel, green: darkChannel, blue: darkChannel, alpha: 1)
        let menuBars: [(NSAppearance.Name, NSColor)] = [(.aqua, .white), (.darkAqua, darkMenuBar)]

        for (name, menuBar) in menuBars {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            let background = try resolved(menuBar, in: appearance)
            for tint in tints {
                let text = try resolved(MenuBarPalette.text(tint), in: appearance)
                XCTAssertGreaterThanOrEqual(contrastRatio(text, background), 4.5, "\(name.rawValue) \(tint)")
            }
        }
    }

    func testRunningBreaksUseTheSameTintBasedColors() throws {
        let shortBreak = MenuBarTint(sessionType: .shortBreak, isRunning: true)
        let longBreak = MenuBarTint(sessionType: .longBreak, isRunning: true)
        XCTAssertEqual(shortBreak, .rest)
        XCTAssertEqual(longBreak, shortBreak)

        let colors = [MenuBarPalette.text, MenuBarPalette.background, MenuBarPalette.textOnBackground]
        for name in appearanceNames {
            let appearance = try XCTUnwrap(NSAppearance(named: name))
            for color in colors {
                XCTAssertEqual(try resolved(color(shortBreak), in: appearance),
                               try resolved(color(longBreak), in: appearance), name.rawValue)
            }
        }
    }

    func testCountdownFontIsBoldWithMonospacedDigits() {
        let font = MenuBarStyle.countdownFont
        XCTAssertTrue(font.fontDescriptor.symbolicTraits.contains(.bold))

        let zeroWidth = MenuBarStyle.width("0", font: font)
        for digit in 1...9 {
            XCTAssertEqual(MenuBarStyle.width(String(digit), font: font), zeroWidth, accuracy: 0.001, "Digit \(digit)")
        }
    }

    func testEverySupportedCountdownFitsTheReservedWidth() {
        let compact = MenuBarStyle(appearance: .coloredCountdown, taskLabel: nil)
        let extended = MenuBarStyle(appearance: .coloredCountdown, taskLabel: nil, countdownLength: 6)
        for seconds in 0...CountdownFormat.maxSeconds {
            let countdown = CountdownFormat.string(seconds)
            let width = MenuBarStyle.width(countdown, font: MenuBarStyle.countdownFont)
            let style = countdown.count == 5 ? compact : extended
            XCTAssertLessThanOrEqual(width, style.countdownWidth, "Countdown \(countdown)")
        }
    }

    @MainActor
    func testStatusItemLengthStaysFixedAsTitlesChange() {
        let states: [(isRunning: Bool, dot: MenuBarTitle.Dot)] = [(false, .hidden), (false, .paused), (true, .running)]
        let countdowns = [0, 59, 60, 1500, 5999, CountdownFormat.maxSeconds]
        let taskLabels: [String?] = [nil, "Write tests"]

        for appearance in MenuBarAppearance.allCases {
            for taskLabel in taskLabels {
                let style = MenuBarStyle(appearance: appearance, taskLabel: taskLabel, countdownLength: 6)
                let view = MenuBarLabelView(style: style)

                for sessionType in SessionType.allCases {
                    for state in states {
                        let tint = MenuBarTint(sessionType: sessionType, isRunning: state.isRunning)
                        for seconds in countdowns {
                            let title = MenuBarTitle(tint: tint, dot: state.dot, sessionType: sessionType,
                                                     seconds: seconds, taskLabel: taskLabel)
                            let rebuiltStyle = MenuBarStyle(appearance: appearance, taskLabel: title.taskLabel,
                                                            countdownLength: 6)
                            let context = "\(appearance), \(sessionType), \(tint), \(state.dot), \(seconds) seconds"
                            XCTAssertEqual(rebuiltStyle.length, style.length, context)

                            view.show(title, countdown: CountdownFormat.string(seconds))
                            XCTAssertEqual(view.title, title, context)
                            XCTAssertEqual(view.style.length, style.length, context)
                        }
                    }
                }
            }
        }
    }

    @MainActor
    func testColoredDotReservesTheSameCountdownPositionInEveryState() throws {
        func rightmostPaintedColumn(appearance: MenuBarAppearance, dot: MenuBarTitle.Dot) throws -> Int {
            let style = MenuBarStyle(appearance: appearance, taskLabel: nil)
            let view = MenuBarLabelView(style: style)
            let width = Int(ceil(style.length)) + 8
            let height = 24
            view.frame.size = CGSize(width: width, height: height)
            view.show(MenuBarTitle(tint: .work, dot: dot, sessionType: .work, seconds: 1500, taskLabel: nil),
                      countdown: "25:00")

            let bitmap = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
            let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = context
            context.cgContext.clear(view.bounds)
            view.draw(view.bounds)

            // The last painted pixel belongs to the countdown. The dot is to its left.
            return try XCTUnwrap((0..<width).last { x in
                (0..<height).contains { y in (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0 }
            })
        }

        let noDot = try rightmostPaintedColumn(appearance: .coloredCountdown, dot: .hidden)
        for dot: MenuBarTitle.Dot in [.hidden, .running, .paused] {
            let column = try rightmostPaintedColumn(appearance: .coloredDot, dot: dot)
            XCTAssertEqual(column - noDot, Int(MenuBarStyle.dotWidth), "\(dot)")
        }
    }

    func testBackgroundAndDotAppearancesAreWiderAndTaskLabelsAddWidth() {
        let countdown = MenuBarStyle(appearance: .coloredCountdown, taskLabel: nil)
        let background = MenuBarStyle(appearance: .coloredBackground, taskLabel: nil)
        let dot = MenuBarStyle(appearance: .coloredDot, taskLabel: nil)
        XCTAssertGreaterThan(background.length, countdown.length)
        XCTAssertGreaterThan(dot.length, countdown.length)

        for style in [countdown, background, dot] {
            let labeled = MenuBarStyle(appearance: style.appearance, taskLabel: "Write tests")
            XCTAssertGreaterThan(labeled.length, style.length, style.appearance.rawValue)
        }
    }

    func testStatusItemRequestsOnlyItsContentWidthForEveryAppearance() {
        for appearance in MenuBarAppearance.allCases {
            for taskLabel in [nil, "Write tests"] as [String?] {
                let style = MenuBarStyle(appearance: appearance, taskLabel: taskLabel)
                let extended = MenuBarStyle(appearance: appearance, taskLabel: taskLabel, countdownLength: 6)
                XCTAssertEqual(style.length, style.contentWidth, appearance.rawValue)
                XCTAssertEqual(extended.length, extended.contentWidth, appearance.rawValue)
                XCTAssertEqual(style.countdownWidth, ceil(MenuBarStyle.textWidth(ofCountdown: "00:00")))
                XCTAssertEqual(extended.countdownWidth, ceil(MenuBarStyle.textWidth(ofCountdown: "000:00")))
                XCTAssertGreaterThan(extended.length, style.length, appearance.rawValue)
                XCTAssertNotEqual(extended, style, appearance.rawValue)
            }
        }
    }

    func testExtendedCountdownKeepsItsWidthBelowOneHundredMinutes() throws {
        let viewModel = h.makeViewModel()
        viewModel.workDuration = 1
        viewModel.workAlarm = AlarmSettings(sound: .silent, volume: 0)
        viewModel.start()
        XCTAssertEqual(MenuBarStyle.countdownLength(for: viewModel.countdownSegmentSeconds), 5)

        h.clock.advance(60)
        viewModel.refresh()
        let completion = try XCTUnwrap(viewModel.pendingCompletion)
        viewModel.extend(completion.id, minutes: 120)
        XCTAssertEqual(viewModel.countdown.timeRemaining, 7_200)
        XCTAssertEqual(MenuBarStyle.countdownLength(for: viewModel.countdownSegmentSeconds), 6)

        h.clock.advance(1_201)
        viewModel.refresh()
        XCTAssertEqual(viewModel.countdown.formattedTime, "99:59")
        XCTAssertEqual(MenuBarStyle.countdownLength(for: viewModel.countdownSegmentSeconds), 6)

        viewModel.reset()
        XCTAssertEqual(MenuBarStyle.countdownLength(for: viewModel.countdownSegmentSeconds), 5)
    }

    func testTaskLabelsLongerThanTwentyCharactersAreTruncated() {
        let atLimit = "12345678901234567890"
        let atLimitStyle = MenuBarStyle(appearance: .coloredCountdown, taskLabel: atLimit)
        let longStyle = MenuBarStyle(appearance: .coloredCountdown, taskLabel: atLimit + "1")

        XCTAssertEqual(atLimitStyle.taskLabel, atLimit)
        XCTAssertEqual(longStyle.taskLabel, "1234567890123456789…")
    }

    func testStyleEqualityUsesAppearanceAndDisplayedTaskLabel() {
        let style = MenuBarStyle(appearance: .coloredCountdown, taskLabel: "Write tests")
        XCTAssertEqual(style, MenuBarStyle(appearance: .coloredCountdown, taskLabel: "Write tests"))
        XCTAssertNotEqual(style, MenuBarStyle(appearance: .coloredBackground, taskLabel: "Write tests"))
        XCTAssertNotEqual(style, MenuBarStyle(appearance: .coloredCountdown, taskLabel: "Read tests"))

        let sharedPrefix = "1234567890123456789"
        let first = MenuBarStyle(appearance: .coloredCountdown, taskLabel: sharedPrefix + "ab")
        let second = MenuBarStyle(appearance: .coloredCountdown, taskLabel: sharedPrefix + "cd")
        XCTAssertEqual(first, second)
    }

    func testCountdownTextWidthMatchesDirectMeasurement() {
        for countdown in ["25:00", "120:00"] {
            let measured = MenuBarStyle.width(countdown, font: MenuBarStyle.countdownFont)
            XCTAssertEqual(MenuBarStyle.textWidth(ofCountdown: countdown), measured, accuracy: 0.5, countdown)
        }
    }

    private func resolved(_ color: NSColor, in appearance: NSAppearance, file: StaticString = #filePath,
                          line: UInt = #line) throws -> NSColor {
        var sRGBColor: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            sRGBColor = color.usingColorSpace(.sRGB)
        }
        return try XCTUnwrap(sRGBColor, "Could not resolve sRGB color in \(appearance.name.rawValue)",
                             file: file, line: line)
    }

    private func contrastRatio(_ first: NSColor, _ second: NSColor) -> CGFloat {
        func linear(_ component: CGFloat) -> CGFloat {
            component <= 0.04045 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }

        func luminance(_ color: NSColor) -> CGFloat {
            0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
        }

        let firstLuminance = luminance(first)
        let secondLuminance = luminance(second)
        return (max(firstLuminance, secondLuminance) + 0.05) / (min(firstLuminance, secondLuminance) + 0.05)
    }
}
