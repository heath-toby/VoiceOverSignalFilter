import AppKit
import Foundation
import SignalFilterCommon

/// Centralises the Accessibility / Automation TCC checks and the System
/// Settings deep-links. Phase 2 only wires Accessibility; Automation
/// arrives with the VoiceOverSpeaker in Phase 3.
enum PermissionsCoordinator {
    static var isAccessibilityTrusted: Bool { Permissions.isAccessibilityTrusted(prompt: false) }

    /// Force this binary into the System Settings → Accessibility list and
    /// optionally show the standard system prompt.
    static func requestAccessibilityTrust() {
        _ = Permissions.isAccessibilityTrusted(prompt: true)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openLoginItemsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.LoginItems-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}
