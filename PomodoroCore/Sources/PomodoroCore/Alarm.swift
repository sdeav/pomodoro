import AVFoundation
import Foundation

public enum AlarmSound: Hashable, Sendable {
    case silent
    /// A sound bundled with the app, by `BuiltInSound.id`.
    case builtIn(String)
    /// A macOS system sound by name, e.g. "Glass".
    case system(String)
    /// File name of a sound imported into the app's sound folder.
    case custom(String)

    public var storageValue: String {
        switch self {
        case .silent: return "silent"
        case .builtIn(let id): return "builtin:\(id)"
        case .system(let name): return "system:\(name)"
        case .custom(let file): return "custom:\(file)"
        }
    }

    public init?(storageValue: String) {
        if storageValue == "silent" { self = .silent; return }
        let parts = storageValue.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2, !parts[1].isEmpty else { return nil }
        switch parts[0] {
        case "builtin": self = .builtIn(parts[1])
        case "system": self = .system(parts[1])
        case "custom": self = .custom(parts[1])
        default: return nil
        }
    }

    public var displayName: String {
        switch self {
        case .silent: return "Silent"
        case .builtIn(let id): return BuiltInSound(id: id)?.title ?? id
        case .system(let name): return name
        case .custom(let file): return (file as NSString).deletingPathExtension
        }
    }
}

public struct AlarmSettings: Equatable, Sendable {
    public var sound: AlarmSound
    /// 0...1
    public var volume: Double {
        didSet { volume = min(1, max(0, volume)) }
    }

    public init(sound: AlarmSound, volume: Double) {
        self.sound = sound
        self.volume = min(1, max(0, volume))
    }

    public static let defaultWork = AlarmSettings(sound: BuiltInSound.warmSuccess.alarmSound, volume: 0.8)
    public static let defaultBreak = AlarmSettings(sound: BuiltInSound.crystalPing.alarmSound, volume: 0.8)

    /// Reads settings stored under `<prefix>AlarmSound` / `<prefix>AlarmVolume`.
    public static func load(prefix: String, from defaults: UserDefaults, fallback: AlarmSettings) -> AlarmSettings {
        let sound = defaults.string(forKey: prefix + "AlarmSound").flatMap(AlarmSound.init(storageValue:)) ?? fallback.sound
        let volume = defaults.object(forKey: prefix + "AlarmVolume") as? Double ?? fallback.volume
        return AlarmSettings(sound: sound, volume: volume)
    }

    public func save(prefix: String, to defaults: UserDefaults) {
        defaults.set(sound.storageValue, forKey: prefix + "AlarmSound")
        defaults.set(volume, forKey: prefix + "AlarmVolume")
    }
}

/// Alarm sounds shipped inside the app. All are by Zeno Sounds, licensed CC BY 4.0;
/// the files are Freesound's public high-quality MP3 previews. Credits also ship in Sounds/CREDITS.md.
public struct BuiltInSound: Hashable, Identifiable, Sendable {
    public static let creator = "Zeno Sounds"
    public static let creatorURL = URL(string: "https://freesound.org/people/zenosounds/")!
    public static let license = "CC BY 4.0"
    public static let licenseURL = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    public static let warmSuccess = BuiltInSound(
        id: "warm-success-notification", title: "Warm Success Notification", freesoundID: 878437)
    public static let crystalPing = BuiltInSound(
        id: "crystal-notification-ping", title: "Crystal Notification Ping", freesoundID: 878433)
    public static let gameOver = BuiltInSound(
        id: "game-over-digital-shutdown", title: "Game Over Digital Shutdown", freesoundID: 878452)
    public static let levelComplete = BuiltInSound(
        id: "level-complete-victory", title: "Level Complete Victory", freesoundID: 878450)

    public static let all = [warmSuccess, crystalPing, gameOver, levelComplete]

    /// Also the bundled file's base name.
    public let id: String
    public let title: String
    public let freesoundID: Int

    public init?(id: String) {
        guard let sound = Self.all.first(where: { $0.id == id }) else { return nil }
        self = sound
    }

    private init(id: String, title: String, freesoundID: Int) {
        self.id = id
        self.title = title
        self.freesoundID = freesoundID
    }

    public var sourceURL: URL { URL(string: "https://freesound.org/people/zenosounds/sounds/\(freesoundID)/")! }
    public var alarmSound: AlarmSound { .builtIn(id) }
    public var fileURL: URL? { Bundle.module.url(forResource: id, withExtension: "mp3", subdirectory: "Sounds") }
}

public struct CustomSound: Hashable, Identifiable, Sendable {
    public let fileName: String
    public let url: URL
    public var id: String { fileName }
    public var displayName: String { (fileName as NSString).deletingPathExtension }
    public var alarmSound: AlarmSound { .custom(fileName) }
}

public enum SoundImportError: LocalizedError, Equatable {
    case unsupportedFormat(String)
    case unreadable(String)

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "“.\(ext)” files aren’t supported. Use MP3, WAV, M4A or AIFF."
        case .unreadable(let name):
            return "“\(name)” couldn’t be read as audio."
        }
    }
}

/// System sounds plus sounds the user imported, which are copied into a local folder.
public final class SoundLibrary {
    public static let supportedExtensions: Set<String> = ["mp3", "wav", "m4a", "aiff", "aif"]

    public static var defaultCustomDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Pomodoro/Sounds", isDirectory: true)
    }

    public static var defaultSystemDirectories: [URL] {
        [
            URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true),
            URL(fileURLWithPath: "/Library/Sounds", isDirectory: true),
            URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Sounds", isDirectory: true),
        ]
    }

    public let customDirectory: URL
    public let systemDirectories: [URL]
    private let fileManager = FileManager.default

    public init(customDirectory: URL = SoundLibrary.defaultCustomDirectory,
                systemDirectories: [URL] = SoundLibrary.defaultSystemDirectories) {
        self.customDirectory = customDirectory
        self.systemDirectories = systemDirectories
    }

    public func systemSoundNames() -> [String] {
        var names = Set<String>()
        for dir in systemDirectories {
            for url in audioFiles(in: dir) {
                names.insert(url.deletingPathExtension().lastPathComponent)
            }
        }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public func customSounds() -> [CustomSound] {
        audioFiles(in: customDirectory)
            .map { CustomSound(fileName: $0.lastPathComponent, url: $0) }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    /// Validates and copies an audio file into the sound folder. Never overwrites an existing import.
    public func importSound(from source: URL) throws -> CustomSound {
        let ext = source.pathExtension.lowercased()
        guard Self.supportedExtensions.contains(ext) else { throw SoundImportError.unsupportedFormat(ext) }
        guard (try? AVAudioPlayer(contentsOf: source)) != nil else {
            throw SoundImportError.unreadable(source.lastPathComponent)
        }

        try fileManager.createDirectory(at: customDirectory, withIntermediateDirectories: true)
        let base = Self.sanitizedBaseName(source.deletingPathExtension().lastPathComponent)
        var fileName = "\(base).\(ext)"
        var counter = 2
        while fileManager.fileExists(atPath: customDirectory.appendingPathComponent(fileName).path) {
            fileName = "\(base) \(counter).\(ext)"
            counter += 1
        }
        let destination = customDirectory.appendingPathComponent(fileName)
        try fileManager.copyItem(at: source, to: destination)
        return CustomSound(fileName: fileName, url: destination)
    }

    public func removeCustomSound(fileName: String) throws {
        guard let url = customURL(fileName) else { return }
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
    }

    /// File to play for a sound, or nil for silence or a missing file.
    public func url(for sound: AlarmSound) -> URL? {
        switch sound {
        case .silent:
            return nil
        case .builtIn(let id):
            return BuiltInSound(id: id)?.fileURL
        case .system(let name):
            for dir in systemDirectories {
                for ext in ["aiff", "aif", "wav", "m4a", "mp3", "caf"] {
                    let url = dir.appendingPathComponent(name).appendingPathExtension(ext)
                    if fileManager.fileExists(atPath: url.path) { return url }
                }
            }
            return nil
        case .custom(let fileName):
            guard let url = customURL(fileName), fileManager.fileExists(atPath: url.path) else { return nil }
            return url
        }
    }

    // MARK: - Private

    /// Rejects anything that would escape the sound folder.
    private func customURL(_ fileName: String) -> URL? {
        guard !fileName.isEmpty, fileName == (fileName as NSString).lastPathComponent,
              fileName != ".", fileName != ".." else { return nil }
        return customDirectory.appendingPathComponent(fileName)
    }

    private func audioFiles(in dir: URL) -> [URL] {
        let files = (try? fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles])) ?? []
        return files.filter { Self.supportedExtensions.contains($0.pathExtension.lowercased()) || $0.pathExtension.lowercased() == "caf" }
    }

    static func sanitizedBaseName(_ name: String) -> String {
        let cleaned = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "Sound" : String(cleaned.prefix(80))
    }
}

/// Plays alarms with AVAudioPlayer. Can repeat an alarm, with a short gap, until stopped.
public final class AlarmPlayer: NSObject, AVAudioPlayerDelegate {
    public enum Outcome: Equatable {
        case played
        case silent
        /// The chosen file is gone; the fallback sound played instead (or nothing was available).
        case fellBack
    }

    /// Pause between the end of one play and the next while repeating.
    public static let repeatGap: TimeInterval = 2

    private let library: SoundLibrary
    private let makeAudioPlayer: (URL) throws -> AVAudioPlayer
    private var player: AVAudioPlayer?
    private var scheduledReplay: DispatchWorkItem?
    /// Bumped on every play/stop so a replay scheduled for an older alarm never fires.
    private var generation = 0

    /// True while an alarm keeps repeating until `stop()`.
    public private(set) var isRepeating = false

    public convenience init(library: SoundLibrary) {
        self.init(library: library, makeAudioPlayer: { try AVAudioPlayer(contentsOf: $0) })
    }

    init(library: SoundLibrary, makeAudioPlayer: @escaping (URL) throws -> AVAudioPlayer) {
        self.library = library
        self.makeAudioPlayer = makeAudioPlayer
    }

    deinit {
        stop()
    }

    @discardableResult
    public func play(_ settings: AlarmSettings, fallback: AlarmSound = .system("Glass"),
                     repeating: Bool = false) -> Outcome {
        stop()
        guard settings.sound != .silent, settings.volume > 0 else { return .silent }
        if let url = library.url(for: settings.sound), start(url, volume: settings.volume, repeating: repeating) {
            return .played
        }
        if let url = library.url(for: fallback) {
            _ = start(url, volume: settings.volume, repeating: repeating)
        }
        return .fellBack
    }

    public func stop() {
        generation += 1
        scheduledReplay?.cancel()
        scheduledReplay = nil
        isRepeating = false
        player?.delegate = nil
        player?.stop()
        player = nil
    }

    public func audioPlayerDidFinishPlaying(_ finished: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self, weak finished] in
            guard let self, let finished, finished === self.player else { return }
            guard flag else { self.stop(); return }
            if self.isRepeating {
                self.scheduleReplay()
            } else {
                finished.delegate = nil
                self.player = nil
            }
        }
    }

    public func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        audioPlayerDidFinishPlaying(player, successfully: false)
    }

    private func scheduleReplay() {
        guard scheduledReplay == nil else { return }
        let scheduledGeneration = generation
        let replay = DispatchWorkItem { [weak self] in
            guard let self, self.generation == scheduledGeneration, let player = self.player else { return }
            self.scheduledReplay = nil
            player.currentTime = 0
            if !player.play() { self.stop() }
        }
        scheduledReplay = replay
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.repeatGap, execute: replay)
    }

    private func start(_ url: URL, volume: Double, repeating: Bool) -> Bool {
        guard let player = try? makeAudioPlayer(url) else { return false }
        player.volume = Float(volume)
        player.prepareToPlay()
        player.delegate = self
        guard player.play() else {
            player.delegate = nil
            return false
        }
        self.player = player
        isRepeating = repeating
        return true
    }
}
