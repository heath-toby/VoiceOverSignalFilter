import AppKit
import Foundation
import SignalFilterCommon

// Helper process entry point.
//
// Modes:
//   SignalFilterHelper                  Setup window (Accessibility +
//                                       login-item registration).
//   SignalFilterHelper --attach <pid>   Attach to a specific Signal pid,
//                                       show menu bar, exit when Signal
//                                       quits. This is what the Watcher
//                                       spawns.
//   SignalFilterHelper --dump  [<pid>]  Phase 1 diagnostic: dump AX tree.
//   SignalFilterHelper --listen [<pid>] Phase 1 diagnostic: log AX events.

let args = CommandLine.arguments

func parseTrailingPID(starting at: Int) -> pid_t? {
    guard args.count > at, let v = pid_t(args[at]) else { return nil }
    return v
}

func startApp(mode: AppDelegate.Mode) -> Int32 {
    let app = NSApplication.shared
    let delegate = AppDelegate(mode: mode)
    app.delegate = delegate
    app.run()
    return 0
}

switch args.dropFirst().first {
case "--dump":
    exit(Phase1Tools.runDump(pidArg: parseTrailingPID(starting: 2)))
case "--listen":
    exit(Phase1Tools.runListen(pidArg: parseTrailingPID(starting: 2)))
case "--attach":
    guard let pid = parseTrailingPID(starting: 2) else {
        FileHandle.standardError.write(Data("--attach requires a pid\n".utf8))
        exit(2)
    }
    exit(startApp(mode: .attached(pid)))
case "--help", "-h":
    print("""
        SignalFilterHelper

          (no args)        Setup window: Accessibility permission and login-item registration.
          --attach <pid>   Attach to a specific Signal Desktop pid; menu bar; exits on Signal quit.
          --dump   [<pid>] Diagnostic: walk Signal's AX tree.
          --listen [<pid>] Diagnostic: log AX events from Signal.

        Without a pid, --dump / --listen / --attach auto-discover Signal by bundle id.
        """)
    exit(0)
case nil:
    exit(startApp(mode: .setup))
case let other:
    FileHandle.standardError.write(Data("Unknown arg: \(other ?? "")\n".utf8))
    exit(2)
}
