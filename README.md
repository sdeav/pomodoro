# Pomodoro

Pomodoro is an offline focus timer for the macOS menu bar. Alternate between work and breaks, label what you're working on, and see where your focus time went.

## Features

- Work, short break, and long break timers with configurable durations and a session count for the long-break cycle.
- A completion panel with options to take or skip a break, start work, or add time to the current session. Automatic transitions are optional.
- Session restore after quitting. Work pauses during system sleep, and optional idle detection pauses work when you step away. Breaks keep counting down during sleep.
- Task labels with recent suggestions, a session log, a daily goal, and focus statistics with a heatmap, charts, and streaks.
- Separate work and break alarms with their own volume, optional repetition, and a choice of built-in sounds, macOS sounds, or imported MP3, WAV, M4A, and AIFF files.
- Customizable global shortcuts, menu bar appearance, and launch at login. Preferences, sessions, and custom sounds are stored on your Mac.

## Install

Pomodoro 2.0.0 requires **macOS 13 Ventura or later**. The release contains a universal app for Apple Silicon and Intel Macs.

1. Download `Pomodoro-2.0.0.zip` and `Pomodoro-2.0.0.zip.sha256` from the [v2.0.0 release](https://github.com/sdeav/pomodoro/releases/tag/v2.0.0).
2. To verify the download, run this from the folder containing both files:

   ```sh
   shasum -a 256 -c Pomodoro-2.0.0.zip.sha256
   ```
3. Extract the ZIP, move `Pomodoro.app` to Applications, and open it. The timer appears in the menu bar.

The release is **ad-hoc signed and unnotarized**. If macOS blocks the first launch, verify the download and go to **System Settings → Privacy & Security → Open Anyway** after trying to open the app. Confirm the exception for Pomodoro when prompted. [Apple’s Gatekeeper instructions](https://support.apple.com/en-us/102445)

## Use the timer

Click the menu bar timer, then click **Start** or press **Control–Option–Space**. The default shortcut to skip a session is **Control–Option–S**. Open the chart or gear button for statistics or settings. You can also open Settings from the menu bar icon’s context menu.

Upgrading an existing Pomodoro installation with bundle ID `com.local.Pomodoro` uses the same preferences and session history. Imported sounds stay in `~/Library/Application Support/Pomodoro/Sounds`.

## Build from source

Use Xcode 16 or later with the macOS SDK. The project uses the local `PomodoroCore` Swift package and needs no external packages or Apple Developer account.

```sh
git clone https://github.com/sdeav/pomodoro.git
cd pomodoro
xcodebuild -project Pomodoro.xcodeproj -scheme Pomodoro -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build build
```

The app is produced at `build/Build/Products/Release/Pomodoro.app`. To run the unit tests, use the commands below. The application unit tests use an isolated Debug test host.

```sh
swift test --package-path PomodoroCore
xcodebuild test -project Pomodoro.xcodeproj -scheme Pomodoro \
  -destination 'platform=macOS' -only-testing:PomodoroTests
```

The separate `PomodoroUITests` suite exercises the menu bar, settings, and completion panel through macOS UI automation.

## Credits and licenses

Pomodoro is based on FocusTimer by lumenworksco. The source and app bundle include the original MIT notice and the copyright for the Pomodoro modifications. [FocusTimer](https://github.com/iPwnds/FocusTimer) · [MIT license](LICENSE)

The four built-in alarms are by Zeno Sounds and distributed under CC BY 4.0. Pomodoro ships the Freesound MP3 previews with their file names changed. The credits identify each sound and are included in the source, the app bundle, and Settings → Alarms. [Sound credits](PomodoroCore/Sources/PomodoroCore/Resources/Sounds/CREDITS.md) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)
