import AppKit
import Foundation

/// Watches a specific Signal Desktop pid; when it goes away, invokes
/// `onTerminate` on the main queue. The helper uses this to exit cleanly
/// the moment Signal does — matching the user-visible "launches with
/// Signal, closes with Signal" lifecycle.
final class SignalTerminationWatcher {
    private let targetPID: pid_t
    private let onTerminate: () -> Void
    private var observer: NSObjectProtocol?

    init(targetPID: pid_t, onTerminate: @escaping () -> Void) {
        self.targetPID = targetPID
        self.onTerminate = onTerminate
    }

    func start() {
        let center = NSWorkspace.shared.notificationCenter
        observer = center.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }
            if app.processIdentifier == self.targetPID {
                self.fire()
            }
        }

        // Belt and suspenders: if Signal had already died before we got
        // here (e.g. observer attached after a race), fire once now.
        if NSRunningApplication(processIdentifier: targetPID) == nil {
            DispatchQueue.main.async { [weak self] in self?.fire() }
        }
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    private func fire() {
        stop()
        onTerminate()
    }

    deinit { stop() }
}
