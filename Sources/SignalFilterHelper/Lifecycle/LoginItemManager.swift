import Foundation
import ServiceManagement
import SignalFilterCommon

/// Manages the LaunchAgent that auto-starts the Watcher at login. The
/// agent's plist lives at
/// `VoiceOverSignalFilter.app/Contents/Library/LaunchAgents/<label>.plist`
/// — registering it with `SMAppService` tells launchd to run the binary
/// referenced by that plist when the user signs in.
enum LoginItemManager {
    static var service: SMAppService {
        SMAppService.agent(plistName: BundleLayout.watcherLaunchAgentPlistName)
    }

    enum Status: Equatable {
        case enabled
        case notFound
        case requiresApproval
        case notRegistered
        case unknown(Int)

        var humanReadable: String {
            switch self {
            case .enabled: return "Enabled"
            case .notFound: return "Plist not found in bundle"
            case .requiresApproval: return "Requires approval in System Settings → General → Login Items"
            case .notRegistered: return "Not registered"
            case .unknown(let raw): return "Unknown (raw=\(raw))"
            }
        }
    }

    static func currentStatus() -> Status {
        switch service.status {
        case .enabled: return .enabled
        case .notFound: return .notFound
        case .requiresApproval: return .requiresApproval
        case .notRegistered: return .notRegistered
        @unknown default: return .unknown(service.status.rawValue)
        }
    }

    @discardableResult
    static func register() -> Result<Status, Error> {
        do {
            try service.register()
            return .success(currentStatus())
        } catch {
            return .failure(error)
        }
    }

    @discardableResult
    static func unregister() -> Result<Status, Error> {
        do {
            try service.unregister()
            return .success(currentStatus())
        } catch {
            return .failure(error)
        }
    }
}
