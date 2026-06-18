import AppKit
import Foundation
import SignalFilterCommon

/// Drives VoiceOver via AppleScript. Calls are serialised on a private
/// queue so two announcements never overlap. The first AppleScript send
/// triggers the system's Automation TCC prompt — the SetupWindow's
/// "Test announcement" button gives the user a deliberate moment to
/// allow it.
final class VoiceOverSpeaker {
    static let shared = VoiceOverSpeaker()

    private let queue = DispatchQueue(label: "voicesignalfilter.speaker", qos: .userInitiated)
    /// VoiceOver on the macOS 27 developer builds has a known
    /// NSRangeException when it receives back-to-back `output` commands
    /// faster than its speech queue can drain. Enforce a minimum gap.
    private let minimumGap: TimeInterval = 0.20
    /// VoiceOver also chokes on very long single-output strings; cap so
    /// it can chew through a long message without internal range errors.
    private let maxLength = 380
    private var lastFiredAt: Date?

    enum SpeakError: Error {
        case applescript(message: String, errorNumber: Int)
        case compileFailed
    }

    private init() {}

    /// Speak `text` through VoiceOver. Returns immediately; the actual
    /// AppleScript round-trip happens on the speaker's queue.
    func say(_ text: String) {
        guard !text.isEmpty else { return }
        queue.async { [text] in
            self.enforceGap()
            _ = self.runScript(text: text)
        }
    }

    /// Synchronous variant used by the "Test announcement" button so the
    /// UI can show success / failure right away.
    @discardableResult
    func sayAndWait(_ text: String) -> Result<Void, SpeakError> {
        queue.sync {
            self.enforceGap()
            return runScript(text: text)
        }
    }

    private func enforceGap() {
        if let last = lastFiredAt {
            let elapsed = Date().timeIntervalSince(last)
            if elapsed < minimumGap {
                Thread.sleep(forTimeInterval: minimumGap - elapsed)
            }
        }
        lastFiredAt = Date()
    }

    private func runScript(text: String) -> Result<Void, SpeakError> {
        let trimmed = text.count > maxLength
            ? String(text.prefix(maxLength)) + "…"
            : text
        let escaped = trimmed
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
            tell application "VoiceOver"
                output "\(escaped)"
            end tell
            """
        guard let script = NSAppleScript(source: source) else {
            return .failure(.compileFailed)
        }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error {
            let message = (error[NSAppleScript.errorMessage] as? String) ?? "AppleScript error"
            let number = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            DebugLog.shared.write("AppleScript error: \(message) (\(number))")
            return .failure(.applescript(message: message, errorNumber: number))
        }
        DebugLog.shared.write("spoke: \(trimmed)")
        return .success(())
    }
}
