import Foundation
import SignalFilterCommon

/// Tiny opt-in debug log written to
/// `~/Library/Logs/VoiceOverSignalFilter/helper.log`. Used only when the
/// Settings toggle is on; otherwise `write` is a no-op so we don't churn
/// the disk during normal operation.
final class DebugLog {
    static let shared = DebugLog()

    var enabled: Bool = true   // forced on for Phase 2 bring-up
    private let queue = DispatchQueue(label: "voicesignalfilter.debuglog")
    private lazy var url: URL = {
        BundleLayout.ensureLogDirectory()
        return BundleLayout.logDirectory.appendingPathComponent("helper.log")
    }()
    private lazy var formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    func write(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        let line = "[\(formatter.string(from: Date()))] \(message())\n"
        queue.async { [url] in
            if let data = line.data(using: .utf8) {
                if FileManager.default.fileExists(atPath: url.path),
                   let handle = try? FileHandle(forWritingTo: url) {
                    do {
                        _ = try handle.seekToEnd()
                        try handle.write(contentsOf: data)
                        try handle.close()
                    } catch {
                        // Best-effort log; swallow on close failure.
                    }
                } else {
                    try? data.write(to: url)
                }
            }
        }
    }
}
