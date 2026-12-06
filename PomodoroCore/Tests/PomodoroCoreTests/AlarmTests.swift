import AVFoundation
import CoreAudio
import Foundation
import XCTest
@testable import PomodoroCore

final class AlarmTests: XCTestCase {
    func testSoundStorageValueRoundTrips() {
        let cases: [(AlarmSound, String)] = [
            (.silent, "silent"),
            (.builtIn("warm-success-notification"), "builtin:warm-success-notification"),
            (.system("Glass"), "system:Glass"),
            (.custom("alarm: morning.wav"), "custom:alarm: morning.wav")
        ]
        for (sound, stored) in cases {
            XCTAssertEqual(sound.storageValue, stored)
            XCTAssertEqual(AlarmSound(storageValue: stored), sound)
        }
    }

    func testInvalidSoundStorageValuesReturnNil() {
        for value in ["", "Glass", "system:", "custom:", "other:Glass", "silent:Glass"] {
            XCTAssertNil(AlarmSound(storageValue: value), "Invalid storage value: \(value)")
        }
    }

    func testSoundStorageValueRejectsLeadingSeparator() {
        XCTAssertNil(AlarmSound(storageValue: ":system:Glass"))
    }

    func testBuiltInSoundDisplayNameUsesTitleOrUnknownID() {
        for sound in BuiltInSound.all {
            XCTAssertEqual(sound.alarmSound.displayName, sound.title)
        }
        XCTAssertEqual(AlarmSound.builtIn("unknown-sound").displayName, "unknown-sound")
    }

    func testDefaultAlarmSettingsUseBuiltInSounds() {
        XCTAssertEqual(AlarmSettings.defaultWork.sound, .builtIn("warm-success-notification"))
        XCTAssertEqual(AlarmSettings.defaultBreak.sound, .builtIn("crystal-notification-ping"))
    }

    func testBuiltInSoundsResolveToBundledPlayableFiles() throws {
        let sounds = BuiltInSound.all
        let library = SoundLibrary()
        XCTAssertEqual(sounds.count, 4)
        XCTAssertEqual(Set(sounds.map(\.id)).count, sounds.count)

        for sound in sounds {
            let url = try XCTUnwrap(sound.fileURL, sound.id)
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), sound.id)
            let fileSize = try XCTUnwrap(url.resourceValues(forKeys: [.fileSizeKey]).fileSize, sound.id)
            XCTAssertGreaterThan(fileSize, 10 * 1_024, sound.id)
            let audio = try AVAudioPlayer(contentsOf: url)
            XCTAssertGreaterThanOrEqual(audio.duration, 1, sound.id)
            XCTAssertLessThanOrEqual(audio.duration, 10, sound.id)
            XCTAssertEqual(library.url(for: sound.alarmSound), url, sound.id)
        }
    }

    func testBuiltInSoundSourcesAndBundledCredits() throws {
        let sounds = BuiltInSound.all
        XCTAssertEqual(Set(sounds.map(\.freesoundID)), Set([878437, 878433, 878452, 878450]))
        let soundURL = try XCTUnwrap(sounds.first?.fileURL)
        let creditsURL = soundURL.deletingLastPathComponent().appendingPathComponent("CREDITS.md")
        let credits = try String(contentsOf: creditsURL, encoding: .utf8)
        XCTAssertTrue(credits.contains("Zeno Sounds"))
        XCTAssertTrue(credits.contains("CC BY 4.0"))

        for sound in sounds {
            let source = "https://freesound.org/people/zenosounds/sounds/\(sound.freesoundID)/"
            XCTAssertEqual(sound.sourceURL.absoluteString, source, sound.id)
            XCTAssertTrue(credits.contains(source), sound.id)
        }
    }

    func testSettingsClampVolumeOnInitializationAndMutation() {
        var settings = AlarmSettings(sound: .silent, volume: -0.25)
        XCTAssertEqual(settings.volume, 0)
        XCTAssertEqual(AlarmSettings(sound: .silent, volume: 1.25).volume, 1)

        settings.volume = 1.5
        XCTAssertEqual(settings.volume, 1)
        settings.volume = -0.5
        XCTAssertEqual(settings.volume, 0)
        settings.volume = 0.4
        XCTAssertEqual(settings.volume, 0.4)
    }

    func testSettingsSaveAndLoadWithFallbackForMissingKeys() throws {
        let defaults = try makeTestDefaults()
        let workFallback = AlarmSettings.defaultWork
        let breakFallback = AlarmSettings.defaultBreak
        XCTAssertEqual(AlarmSettings.load(prefix: "work", from: defaults, fallback: workFallback), workFallback)
        XCTAssertEqual(AlarmSettings.load(prefix: "break", from: defaults, fallback: breakFallback), breakFallback)

        defaults.set("silent", forKey: "workAlarmSound")
        XCTAssertEqual(
            AlarmSettings.load(prefix: "work", from: defaults, fallback: workFallback),
            AlarmSettings(sound: .silent, volume: 0.8)
        )
        defaults.set(0.3, forKey: "breakAlarmVolume")
        XCTAssertEqual(
            AlarmSettings.load(prefix: "break", from: defaults, fallback: breakFallback),
            AlarmSettings(sound: .builtIn("crystal-notification-ping"), volume: 0.3)
        )

        let saved = AlarmSettings(sound: .custom("alarm: morning.wav"), volume: 0.5)
        saved.save(prefix: "work", to: defaults)
        XCTAssertEqual(AlarmSettings.load(prefix: "work", from: defaults, fallback: workFallback), saved)
    }

    func testWAVImportsUseUniqueNamesAndCanBeListedResolvedAndRemoved() throws {
        let (root, library) = try makeLibrary()
        let source = root.appendingPathComponent("name.wav")
        try writeSilentWAV(to: source)

        let first = try library.importSound(from: source)
        let second = try library.importSound(from: source)

        XCTAssertEqual(first.fileName, "name.wav")
        XCTAssertEqual(second.fileName, "name 2.wav")
        XCTAssertEqual(Set(library.customSounds().map(\.fileName)), Set(["name.wav", "name 2.wav"]))
        XCTAssertEqual(library.url(for: .custom("name.wav")), first.url)
        XCTAssertEqual(library.url(for: .custom("name 2.wav")), second.url)
        XCTAssertEqual(try Data(contentsOf: first.url), try Data(contentsOf: source))

        try library.removeCustomSound(fileName: "name.wav")
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.path))
        XCTAssertNil(library.url(for: .custom("name.wav")))
        XCTAssertEqual(library.customSounds().map(\.fileName), ["name 2.wav"])
    }

    func testImportRejectsUnsupportedExtensionAndUnreadableAudio() throws {
        let (root, library) = try makeLibrary()
        let text = root.appendingPathComponent("notes.txt")
        let corruptMP3 = root.appendingPathComponent("bad.mp3")
        let garbage = Data("This is not audio.".utf8)
        try garbage.write(to: text)
        try garbage.write(to: corruptMP3)

        XCTAssertThrowsError(try library.importSound(from: text)) { error in
            XCTAssertEqual(error as? SoundImportError, .unsupportedFormat("txt"))
        }
        XCTAssertThrowsError(try library.importSound(from: corruptMP3)) { error in
            XCTAssertEqual(error as? SoundImportError, .unreadable("bad.mp3"))
        }
        XCTAssertTrue(library.customSounds().isEmpty)
    }

    func testCustomSoundLookupRejectsMissingFilesAndPaths() throws {
        let (root, library) = try makeLibrary()
        let nested = library.customDirectory.appendingPathComponent("a", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try writeSilentWAV(to: root.appendingPathComponent("x.wav"))
        try writeSilentWAV(to: nested.appendingPathComponent("b.wav"))

        XCTAssertNil(library.url(for: .custom("missing.wav")))
        XCTAssertNil(library.url(for: .custom("../x.wav")))
        XCTAssertNil(library.url(for: .custom("a/b.wav")))
    }

    func testSystemSoundNamesAndURLsUseConfiguredDirectory() throws {
        let (_, library) = try makeLibrary()
        let systemDirectory = try XCTUnwrap(library.systemDirectories.first)
        try FileManager.default.createDirectory(at: systemDirectory, withIntermediateDirectories: true)
        let glass = systemDirectory.appendingPathComponent("Glass.aiff")
        try Data().write(to: glass)

        XCTAssertEqual(library.systemSoundNames(), ["Glass"])
        XCTAssertEqual(library.url(for: .system("Glass")), glass)
        XCTAssertNil(library.url(for: .system("Missing")))
        XCTAssertNil(library.url(for: .silent))
    }

    func testPlayerReturnsSilentForSilentSoundOrZeroVolume() throws {
        let (_, library) = try makeLibrary()
        let player = AlarmPlayer(library: library)
        let cases = [
            AlarmSettings(sound: .silent, volume: 0.8),
            AlarmSettings(sound: .system("Glass"), volume: 0)
        ]
        for settings in cases {
            XCTAssertEqual(player.play(settings), .silent)
            XCTAssertEqual(player.play(settings, repeating: true), .silent)
            XCTAssertFalse(player.isRepeating)
        }
    }

    func testFinishedPreviewReleasesPlayerAndNextPreviewRecreatesIt() {
        weak var audio: TestAudioPlayer?
        var created = 0
        let player = AlarmPlayer(library: SoundLibrary()) { url in
            let newAudio = try TestAudioPlayer(contentsOf: url)
            audio = newAudio
            created += 1
            return newAudio
        }

        for expectedCount in 1...2 {
            XCTAssertEqual(player.play(.defaultWork), .played)
            XCTAssertEqual(created, expectedCount)
            XCTAssertTrue(audio?.delegate === player)
            autoreleasepool { audio?.finish() }
            flushAudioCallbacks()
            XCTAssertNil(audio)
            XCTAssertFalse(player.isRepeating)
        }
    }

    func testStopReleasesPlayerWithCallbackAlreadyQueuedAndNextPreviewSurvives() {
        weak var audio: TestAudioPlayer?
        let player = AlarmPlayer(library: SoundLibrary()) { url in
            let newAudio = try TestAudioPlayer(contentsOf: url)
            audio = newAudio
            return newAudio
        }

        XCTAssertEqual(player.play(.defaultWork, repeating: true), .played)
        autoreleasepool {
            let stoppedAudio = audio
            stoppedAudio?.finish()
            player.stop()
            XCTAssertEqual(stoppedAudio?.stopCount, 1)
            XCTAssertNil(stoppedAudio?.delegate)
        }
        XCTAssertNil(audio)
        XCTAssertFalse(player.isRepeating)

        XCTAssertEqual(player.play(.defaultBreak), .played)
        flushAudioCallbacks()
        XCTAssertTrue(audio?.delegate === player)
        player.stop()
        XCTAssertNil(audio)
    }

    func testRepeatingAlarmReplaysTheSamePlayerAfterTwoSeconds() {
        weak var audio: TestAudioPlayer?
        var urls: [URL] = []
        let replayStarted = expectation(description: "The same player starts again")
        let player = AlarmPlayer(library: SoundLibrary()) { url in
            let newAudio = try TestAudioPlayer(contentsOf: url)
            audio = newAudio
            urls.append(url)
            return newAudio
        }
        let settings = AlarmSettings(sound: .builtIn("missing"), volume: 0.4)
        XCTAssertEqual(player.play(settings, fallback: AlarmSettings.defaultWork.sound, repeating: true), .fellBack)
        let finishedAt = ProcessInfo.processInfo.systemUptime
        audio?.onPlay = {
            XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - finishedAt, 1.95)
            replayStarted.fulfill()
        }
        audio?.currentTime = 0.5
        autoreleasepool { audio?.finish() }
        flushAudioCallbacks()
        XCTAssertEqual(audio?.playCount, 1)
        XCTAssertTrue(player.isRepeating)

        wait(for: [replayStarted], timeout: 4)
        XCTAssertEqual(AlarmPlayer.repeatGap, 2)
        XCTAssertEqual(urls.count, 1)
        XCTAssertEqual(urls.first, BuiltInSound.warmSuccess.fileURL)
        XCTAssertEqual(audio?.playCount, 2)
        XCTAssertEqual(audio?.currentTime, 0)
        XCTAssertEqual(audio?.volume, 0.4)
        XCTAssertTrue(player.isRepeating)
        player.stop()
        XCTAssertNil(audio)
        XCTAssertFalse(player.isRepeating)
    }

    func testStopDuringRepeatGapCancelsPendingReplay() {
        weak var audio: TestAudioPlayer?
        let unexpectedReplay = expectation(description: "Canceled repeat must stay canceled")
        unexpectedReplay.isInverted = true
        var created = 0
        let player = AlarmPlayer(library: SoundLibrary()) { url in
            let newAudio = try TestAudioPlayer(contentsOf: url)
            audio = newAudio
            created += 1
            if created > 1 { newAudio.onPlay = { unexpectedReplay.fulfill() } }
            return newAudio
        }

        XCTAssertEqual(player.play(.defaultWork, repeating: true), .played)
        audio?.onPlay = { unexpectedReplay.fulfill() }
        autoreleasepool { audio?.finish() }
        flushAudioCallbacks()
        XCTAssertTrue(player.isRepeating)
        player.stop()
        XCTAssertNil(audio)
        XCTAssertFalse(player.isRepeating)
        wait(for: [unexpectedReplay], timeout: AlarmPlayer.repeatGap + 0.2)
    }

    func testReplayFailureReleasesPlayerAndEndsRepetition() {
        weak var audio: TestAudioPlayer?
        let replayAttempted = expectation(description: "Player attempts to replay")
        let player = AlarmPlayer(library: SoundLibrary()) { url in
            let newAudio = try TestAudioPlayer(contentsOf: url)
            audio = newAudio
            return newAudio
        }

        XCTAssertEqual(player.play(.defaultWork, repeating: true), .played)
        audio?.playSucceeds = false
        audio?.onPlay = { replayAttempted.fulfill() }
        autoreleasepool { audio?.finish() }

        wait(for: [replayAttempted], timeout: AlarmPlayer.repeatGap + 2)
        XCTAssertNil(audio)
        XCTAssertFalse(player.isRepeating)
    }

    func testDecodeErrorReleasesPlayerAndEndsRepetition() {
        weak var audio: TestAudioPlayer?
        let player = AlarmPlayer(library: SoundLibrary()) { url in
            let newAudio = try TestAudioPlayer(contentsOf: url)
            audio = newAudio
            return newAudio
        }

        XCTAssertEqual(player.play(.defaultWork, repeating: true), .played)
        autoreleasepool {
            if let audio { player.audioPlayerDecodeErrorDidOccur(audio, error: nil) }
        }
        flushAudioCallbacks()
        XCTAssertNil(audio)
        XCTAssertFalse(player.isRepeating)
    }

    func testPlayerRepeatsWhenRequestedAndStopsRepeating() throws {
        var outputDevice = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout.size(ofValue: outputDevice))
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &outputDevice
        )
        try XCTSkipIf(status != noErr || outputDevice == kAudioObjectUnknown, "Core Audio has no default output device")

        let (_, library) = try makeLibrary()
        try FileManager.default.createDirectory(at: library.customDirectory, withIntermediateDirectories: true)
        try writeSilentWAV(to: library.customDirectory.appendingPathComponent("alarm.wav"))
        let player = AlarmPlayer(library: library)
        defer { player.stop() }
        let settings = AlarmSettings(sound: .custom("alarm.wav"), volume: 0.8)

        XCTAssertEqual(player.play(settings, repeating: true), .played)
        XCTAssertTrue(player.isRepeating)
        player.stop()
        XCTAssertFalse(player.isRepeating)

        XCTAssertEqual(player.play(settings, repeating: false), .played)
        XCTAssertFalse(player.isRepeating)
    }

    func testPlayerReportsFallbackWhenCustomAndFallbackFilesAreMissing() throws {
        let (_, library) = try makeLibrary()
        let player = AlarmPlayer(library: library)
        let settings = AlarmSettings(sound: .custom("missing.wav"), volume: 0.8)

        XCTAssertEqual(player.play(settings, fallback: .system("Missing")), .fellBack)
    }

    private func flushAudioCallbacks() {
        let flushed = expectation(description: "Audio callback delivered")
        DispatchQueue.main.async { flushed.fulfill() }
        wait(for: [flushed], timeout: 1)
    }

    private func makeLibrary() throws -> (root: URL, library: SoundLibrary) {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: false)
        addTeardownBlock { try fileManager.removeItem(at: root) }

        let customDirectory = root.appendingPathComponent("Custom", isDirectory: true)
        let systemDirectory = root.appendingPathComponent("System", isDirectory: true)
        return (root, SoundLibrary(customDirectory: customDirectory, systemDirectories: [systemDirectory]))
    }

    private func writeSilentWAV(to url: URL) throws {
        let sampleRate: UInt32 = 8_000
        let pcm = Data(repeating: 0, count: 512 * 2)
        var wav = Data("RIFF".utf8)

        func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { wav.append(contentsOf: $0) }
        }

        appendLittleEndian(UInt32(36 + pcm.count))
        wav.append(contentsOf: "WAVEfmt ".utf8)
        appendLittleEndian(UInt32(16)) // PCM format chunk size
        appendLittleEndian(UInt16(1))  // PCM encoding
        appendLittleEndian(UInt16(1))  // Mono
        appendLittleEndian(sampleRate)
        appendLittleEndian(sampleRate * 2) // Bytes per second
        appendLittleEndian(UInt16(2))      // Bytes per frame
        appendLittleEndian(UInt16(16))     // Bits per sample
        wav.append(contentsOf: "data".utf8)
        appendLittleEndian(UInt32(pcm.count))
        wav.append(pcm)
        try wav.write(to: url)
    }
}

private final class TestAudioPlayer: AVAudioPlayer {
    private(set) var playCount = 0
    private(set) var stopCount = 0
    var playSucceeds = true
    var onPlay: (() -> Void)?

    override func prepareToPlay() -> Bool { true }
    override func play() -> Bool {
        playCount += 1
        onPlay?()
        return playSucceeds
    }
    override func stop() { stopCount += 1 }

    func finish() {
        delegate?.audioPlayerDidFinishPlaying?(self, successfully: true)
    }
}
