import ApplicationServices
import Foundation

/// Lightweight checks for the two TCC grants the Signal Filter requires:
/// Accessibility (to attach AXObservers to Signal) and Automation (to
/// drive VoiceOver via AppleScript).
public enum Permissions {
    /// Returns whether this process is currently trusted for Accessibility.
    /// `prompt: true` opens System Settings if untrusted.
    public static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options: CFDictionary = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
