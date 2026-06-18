import AppKit
import Foundation
import SignalFilterCommon

/// Spawns one `SignalFilterHelper --attach <pid>` per Signal Desktop
/// session, and tears those processes down when they exit. The Watcher
/// itself never touches AX; it just keeps the helper population in sync
/// with the set of running Signal processes.
final class HelperLauncher {
    private var helpers: [pid_t: Process] = [:]
    private let helperURL: URL
    private let queue = DispatchQueue(label: "voicesignalfilter.watcher")

    init?(watcherExecutableURL: URL) {
        guard let url = BundleLayout.helperExecutableURL(relativeTo: watcherExecutableURL) else {
            FileHandle.standardError.write(Data(
                "Watcher could not locate the helper binary next to itself.\n".utf8
            ))
            return nil
        }
        self.helperURL = url
    }

    func spawnHelper(forSignalPID pid: pid_t) {
        queue.sync {
            if let existing = helpers[pid], existing.isRunning {
                // Already attached; nothing to do.
                return
            }
            let process = Process()
            process.executableURL = helperURL
            process.arguments = ["--attach", String(pid)]
            process.terminationHandler = { [weak self] terminated in
                self?.queue.async {
                    self?.helpers[pid] = nil
                    FileHandle.standardError.write(Data(
                        "Helper for pid \(pid) exited (status \(terminated.terminationStatus)).\n".utf8
                    ))
                }
            }
            do {
                try process.run()
                helpers[pid] = process
            } catch {
                FileHandle.standardError.write(Data(
                    "Failed to launch helper for pid \(pid): \(error.localizedDescription)\n".utf8
                ))
            }
        }
    }

    func handleSignalTerminated(pid: pid_t) {
        queue.sync {
            // Helpers terminate themselves via SignalTerminationWatcher; we
            // just clear bookkeeping here. Skipping `terminate()` avoids
            // racing the helper's own clean shutdown.
            helpers[pid] = nil
        }
    }
}
