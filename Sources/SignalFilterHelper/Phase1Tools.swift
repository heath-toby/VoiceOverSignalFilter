import ApplicationServices
import AppKit
import Foundation
import SignalFilterCommon

/// Phase 1 utilities: dump Signal's AX tree, install a children-changed
/// observer at the app root and log events. Run via:
///
///     SignalFilterHelper --dump            # auto-find Signal
///     SignalFilterHelper --dump <pid>      # explicit pid
///     SignalFilterHelper --listen          # auto-find Signal, log events
///     SignalFilterHelper --listen <pid>
enum Phase1Tools {
    static func runDump(pidArg: pid_t?) -> Int32 {
        guard let pid = resolveSignalPID(pidArg) else { return 2 }
        guard ensureAccessibility() else { return 3 }
        let app = AXUIElementCreateApplication(pid)
        print("== AX tree for pid \(pid) (Signal Desktop) ==")
        AXTreeDumper(maxDepth: 40, maxNodes: 8000).dump(app)
        return 0
    }

    static func runListen(pidArg: pid_t?) -> Int32 {
        guard let pid = resolveSignalPID(pidArg) else { return 2 }
        guard ensureAccessibility() else { return 3 }
        let app = AXUIElementCreateApplication(pid)

        var observer: AXObserver?
        let err = AXObserverCreate(pid, axEventCallback, &observer)
        guard err == .success, let observer else {
            print("AXObserverCreate failed: \(err.rawValue)")
            return 4
        }

        let notifications: [String] = [
            AXNotification.childrenChanged,
            AXNotification.layoutChanged,
            AXNotification.windowCreated,
            AXNotification.focusedUIElementChanged,
            AXNotification.valueChanged,
        ]
        for name in notifications {
            let addErr = AXObserverAddNotification(observer, app, name as CFString, nil)
            if addErr != .success {
                print("  add(\(name)) -> \(addErr.rawValue)")
            }
        }
        let source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)

        print("== Listening on pid \(pid). Ctrl-C to exit. ==")
        // Tickle the user so they know it's alive.
        signal(SIGINT) { _ in
            print("\n== Exiting ==")
            exit(0)
        }
        CFRunLoopRun()
        return 0
    }

    // MARK: -

    private static let axEventCallback: AXObserverCallback = { _, element, notification, _ in
        let role = element.axRole ?? "?"
        let id = element.domIdentifier ?? ""
        let classes = element.domClassList.joined(separator: " ")
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current,
                                                formatOptions: [.withTime, .withColonSeparatorInTime])
        var line = "[\(stamp)] \(notification as String)  role=\(role)"
        if !id.isEmpty { line += " id=\(id)" }
        if !classes.isEmpty { line += " class=[\(classes)]" }
        print(line)
    }

    private static func resolveSignalPID(_ explicit: pid_t?) -> pid_t? {
        if let explicit { return explicit }
        for id in SignalDOMMarkers.BundleID.all {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: id).first {
                return app.processIdentifier
            }
        }
        FileHandle.standardError.write(Data("Signal Desktop is not running. Open it, or pass a pid.\n".utf8))
        return nil
    }

    private static func ensureAccessibility() -> Bool {
        if Permissions.isAccessibilityTrusted(prompt: false) { return true }
        FileHandle.standardError.write(Data("""
            This process is not trusted for Accessibility. Grant access in
            System Settings -> Privacy & Security -> Accessibility, then
            re-run.

            (Calling AXIsProcessTrustedWithOptions(prompt:true) so the prompt
            appears now if your build environment hasn't shown it yet.)

            """.utf8))
        _ = Permissions.isAccessibilityTrusted(prompt: true)
        return false
    }
}
