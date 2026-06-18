import AppKit
import Foundation
import SignalFilterCommon

// Watcher process — runs at login as a LaunchAgent.
//
// One job: observe NSWorkspace for Signal Desktop launching or quitting,
// and spawn / track SignalFilterHelper accordingly. No UI, no AX, no
// AppleScript. Sleeps until launchd notifies us of app events.

guard let selfURL = Bundle.main.executableURL ?? URL(string: CommandLine.arguments[0]) else {
    FileHandle.standardError.write(Data("Could not resolve own executable URL.\n".utf8))
    exit(1)
}

guard let launcher = HelperLauncher(watcherExecutableURL: selfURL) else {
    exit(1)
}

let workspace = NSWorkspace.shared
let center = workspace.notificationCenter

// Catch Signal sessions that started before the watcher did.
for id in SignalDOMMarkers.BundleID.all {
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
        launcher.spawnHelper(forSignalPID: app.processIdentifier)
    }
}

let launchObserver = center.addObserver(
    forName: NSWorkspace.didLaunchApplicationNotification,
    object: nil,
    queue: .main
) { notification in
    guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    else { return }
    guard let bundleID = app.bundleIdentifier,
          SignalDOMMarkers.BundleID.all.contains(bundleID)
    else { return }
    launcher.spawnHelper(forSignalPID: app.processIdentifier)
}

let terminateObserver = center.addObserver(
    forName: NSWorkspace.didTerminateApplicationNotification,
    object: nil,
    queue: .main
) { notification in
    guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    else { return }
    guard let bundleID = app.bundleIdentifier,
          SignalDOMMarkers.BundleID.all.contains(bundleID)
    else { return }
    launcher.handleSignalTerminated(pid: app.processIdentifier)
}

// Keep references alive for the lifetime of the process.
_ = launchObserver
_ = terminateObserver

// Run forever — launchd will SIGTERM us on logout.
RunLoop.main.run()
