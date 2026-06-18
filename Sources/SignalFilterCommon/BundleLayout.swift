import Foundation

/// Layout conventions shared between Watcher and Helper. Both binaries live
/// inside `VoiceOverSignalFilter.app/Contents/MacOS/`, and the LaunchAgent
/// plist that auto-starts the Watcher lives at
/// `Contents/Library/LaunchAgents/<label>.plist`.
public enum BundleLayout {
    public static let bundleIdentifier = "local.heath-toby.voicesignalfilter"
    public static let watcherLaunchAgentLabel = "local.heath-toby.voicesignalfilter.watcher"
    public static var watcherLaunchAgentPlistName: String { "\(watcherLaunchAgentLabel).plist" }

    public static let helperExecutableName = "SignalFilterHelper"
    public static let watcherExecutableName = "SignalFilterWatcher"

    /// Path to the sibling helper binary inside the same .app bundle, or
    /// nil if the caller isn't running from a bundle (e.g. `swift run`).
    public static func helperExecutableURL(relativeTo selfURL: URL) -> URL? {
        // selfURL is .../Contents/MacOS/<binary>
        let dir = selfURL.deletingLastPathComponent()
        let candidate = dir.appendingPathComponent(helperExecutableName)
        return FileManager.default.isExecutableFile(atPath: candidate.path) ? candidate : nil
    }

    /// The user log directory; created lazily.
    public static var logDirectory: URL {
        let base = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Logs/VoiceOverSignalFilter")
    }

    public static func ensureLogDirectory() {
        try? FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
    }
}
