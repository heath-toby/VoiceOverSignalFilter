import Foundation
import SignalFilterCommon

/// User-tunable toggles persisted via UserDefaults. Mirrors the toggles
/// the NVDA and Orca ports expose; defaults match the Orca port.
final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private enum Key {
        static let masterEnabled = "masterEnabled"
        static let announceReceived = "announceReceived"
        static let announceSent = "announceSent"
        static let announceTyping = "announceTyping"
        static let announceTypingStopped = "announceTypingStopped"
        static let debugLogging = "debugLogging"
    }

    private init() {
        defaults.register(defaults: [
            Key.masterEnabled: true,
            Key.announceReceived: true,
            Key.announceSent: true,
            Key.announceTyping: true,
            Key.announceTypingStopped: true,
            Key.debugLogging: false,
        ])
    }

    var masterEnabled: Bool {
        get { defaults.bool(forKey: Key.masterEnabled) }
        set { defaults.set(newValue, forKey: Key.masterEnabled) }
    }

    var announceReceived: Bool {
        get { defaults.bool(forKey: Key.announceReceived) }
        set { defaults.set(newValue, forKey: Key.announceReceived) }
    }

    var announceSent: Bool {
        get { defaults.bool(forKey: Key.announceSent) }
        set { defaults.set(newValue, forKey: Key.announceSent) }
    }

    var announceTyping: Bool {
        get { defaults.bool(forKey: Key.announceTyping) }
        set { defaults.set(newValue, forKey: Key.announceTyping) }
    }

    var announceTypingStopped: Bool {
        get { defaults.bool(forKey: Key.announceTypingStopped) }
        set { defaults.set(newValue, forKey: Key.announceTypingStopped) }
    }

    var debugLogging: Bool {
        get { defaults.bool(forKey: Key.debugLogging) }
        set {
            defaults.set(newValue, forKey: Key.debugLogging)
            DebugLog.shared.enabled = newValue
        }
    }
}
