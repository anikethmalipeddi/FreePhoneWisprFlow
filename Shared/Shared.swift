// Used by both the app and the keyboard: the shared App Group folder, the
// speech model's location, and settings.

import FluidAudio
import Foundation
import os

let log = Logger(subsystem: "freephonewisprflow", category: "dictation")

enum AppGroup {
    static let id = Bundle.main.object(forInfoDictionaryKey: "AppGroupID") as? String ?? ""

    /// nil in the keyboard until the user turns on Full Access.
    static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }

    static var defaults: UserDefaults? { UserDefaults(suiteName: id) }
}

/// NVIDIA Parakeet TDT v2 (English), converted to Core ML by FluidInference.
/// The app downloads it once; the keyboard loads it from the App Group.
enum SpeechModel {
    static let version: AsrModelVersion = .v2

    static var folder: URL? {
        AppGroup.container?
            .appendingPathComponent("Library/Application Support/Models", isDirectory: true)
            .appendingPathComponent(AsrModels.defaultCacheDirectory(for: version).lastPathComponent, isDirectory: true)
    }

    /// Checks that the files are complete, so a download that was cut off
    /// isn't mistaken for a finished one.
    static var isDownloaded: Bool {
        guard let folder else { return false }
        return AsrModels.modelsExist(at: folder, version: version)
    }
}

enum Settings {
    private static let replacementsKey = "replacements"
    private static let yourWordsKey = "yourWords"
    private static let keyboardSeenKey = "keyboardSeen"

    /// One rule per line: `what it hears = what to type`.
    static var replacements: String {
        get { AppGroup.defaults?.string(forKey: replacementsKey) ?? "" }
        set { AppGroup.defaults?.set(newValue, forKey: replacementsKey) }
    }

    /// Names and slang to never correct, one per line.
    static var yourWords: String {
        get { AppGroup.defaults?.string(forKey: yourWordsKey) ?? "" }
        set { AppGroup.defaults?.set(newValue, forKey: yourWordsKey) }
    }

    /// The keyboard can only write here with Full Access on, so this being
    /// true tells the app that both setup switches were flipped.
    static var keyboardSeen: Bool {
        get { AppGroup.defaults?.bool(forKey: keyboardSeenKey) ?? false }
        set { AppGroup.defaults?.set(newValue, forKey: keyboardSeenKey) }
    }

    // MARK: Same switches as Settings › General › Keyboard, same defaults.

    enum Switch: String, CaseIterable {
        case autoCapitalization, autoCorrection, predictiveText, smartPunctuation, periodShortcut, capsLock
        case characterPreview, haptics

        var isOn: Bool {
            get { AppGroup.defaults?.object(forKey: rawValue) as? Bool ?? (self != .haptics) }
            nonmutating set { AppGroup.defaults?.set(newValue, forKey: rawValue) }
        }
    }

    /// What the keyboard has learned about your words.
    static var learnedWordsFile: URL? { AppGroup.container?.appendingPathComponent("learned-words.json") }
}
