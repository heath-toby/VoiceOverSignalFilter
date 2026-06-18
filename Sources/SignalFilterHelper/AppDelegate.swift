import AppKit
import Foundation
import SignalFilterCommon

/// Helper app coordinator. Two run modes:
///
///  • `.attached(pid)` — Watcher (or a manual `--attach <pid>`) spawned us
///    to follow a specific Signal Desktop process. Activation policy is
///    `.accessory`, we show a menu bar item, install the AX session, and
///    exit when Signal exits.
///
///  • `.setup` — User opened the .app directly from Finder. Activation
///    policy is `.regular`, we show the SetupWindow for permissions and
///    login-item registration, and quit when the window closes.
final class AppDelegate: NSObject, NSApplicationDelegate {
    enum Mode {
        case attached(pid_t)
        case setup
    }

    let mode: Mode

    private var menuBarController: MenuBarController?
    private var axSession: AXSignalSession?
    private var scanner: TimelineScanner?
    private var terminationWatcher: SignalTerminationWatcher?
    private var setupWindow: SetupWindowController?

    init(mode: Mode) {
        self.mode = mode
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        switch mode {
        case .attached(let pid):
            NSApp.setActivationPolicy(.accessory)
            startAttachedMode(pid: pid)
        case .setup:
            NSApp.setActivationPolicy(.regular)
            startSetupMode()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        terminationWatcher?.stop()
        axSession?.stop()
        menuBarController?.uninstall()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Only relevant in setup mode; attached mode has no windows.
        if case .attached = mode { return false }
        return true
    }

    // MARK: - Attached mode

    private func startAttachedMode(pid: pid_t) {
        DebugLog.shared.write("attached mode: pid=\(pid)")

        let menu = MenuBarController()
        menu.delegate = self
        menu.install()
        menuBarController = menu

        let watcher = SignalTerminationWatcher(targetPID: pid) { [weak self] in
            DebugLog.shared.write("Signal terminated; helper exiting")
            self?.gracefulExit()
        }
        watcher.start()
        terminationWatcher = watcher

        guard PermissionsCoordinator.isAccessibilityTrusted else {
            DebugLog.shared.write("attached mode: accessibility not trusted; running with menu bar only")
            return
        }

        DebugLog.shared.enabled = SettingsStore.shared.debugLogging
        let session = AXSignalSession(pid: pid)
        let scanner = TimelineScanner(session: session)
        let ok = session.start { [weak scanner] event in scanner?.handle(event) }
        if ok {
            self.axSession = session
            self.scanner = scanner
            scanner.bootstrap()
        }
    }

    // MARK: - Setup mode

    private func startSetupMode() {
        PermissionsCoordinator.requestAccessibilityTrust()
        let controller = SetupWindowController()
        setupWindow = controller
        controller.presentForSetup()
    }

    // MARK: -

    private func gracefulExit() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: MenuBarControllerDelegate {
    func menuBarControllerDidRequestSettings(_ controller: MenuBarController) {
        if setupWindow == nil { setupWindow = SetupWindowController() }
        setupWindow?.presentFromMenuBar()
    }

    func menuBarControllerDidRequestTreeDump(_ controller: MenuBarController) {
        guard let session = axSession else { return }
        let dest = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/signal-ax-dump.txt")
        var lines: [String] = []
        lines.append("# VoiceOver Signal Filter — AX tree dump")
        lines.append("# pid: \(session.pid)")
        lines.append("# Generated: \(Date())")
        lines.append("")
        let dumper = AXTreeDumper(maxDepth: 40, maxNodes: 12000) { lines.append($0) }
        dumper.dump(session.appElement)
        do {
            try lines.joined(separator: "\n").write(to: dest, atomically: true, encoding: .utf8)
            DebugLog.shared.write("dumped AX tree: \(lines.count) lines -> \(dest.path)")
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        } catch {
            DebugLog.shared.write("tree dump failed: \(error.localizedDescription)")
        }
    }

    func menuBarControllerDidRequestQuit(_ controller: MenuBarController) {
        gracefulExit()
    }
}
