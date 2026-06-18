import ApplicationServices
import AppKit
import Foundation
import SignalFilterCommon

/// Owns the AXObserver(s) on a single Signal Desktop process for the
/// helper's lifetime. Phase 2 installs the app-root observer and logs
/// events; Phase 3 replaces the inline logger with a `TimelineScanner`,
/// `OutgoingDetector`, and `TypingStateMachine`.
final class AXSignalSession {
    let pid: pid_t
    let appElement: AXUIElement
    private var observer: AXObserver?
    private var subscribedNotifications: Set<String> = []
    private var attachedTimeline: AXUIElement?
    private var timelineSubscriptions: Set<String> = []
    private var onEvent: ((AXSignalEvent) -> Void)?

    init(pid: pid_t) {
        self.pid = pid
        self.appElement = AXUIElementCreateApplication(pid)
    }

    /// Install the app-level observer. Caller receives every notification
    /// fired against the application root. Returns false if the AXObserver
    /// could not be created (typically: Accessibility not granted).
    @discardableResult
    func start(onEvent: @escaping (AXSignalEvent) -> Void) -> Bool {
        guard observer == nil else { return true }
        self.onEvent = onEvent

        var newObserver: AXObserver?
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let createErr = AXObserverCreate(pid, axCallback, &newObserver)
        guard createErr == .success, let newObserver else {
            DebugLog.shared.write("AXObserverCreate failed: \(createErr.rawValue)")
            return false
        }

        let notifications: [String] = [
            AXNotification.childrenChanged,
            AXNotification.layoutChanged,
            AXNotification.windowCreated,
            AXNotification.focusedUIElementChanged,
            AXNotification.focusedWindowChanged,
            AXNotification.valueChanged,
        ]
        for name in notifications {
            let err = AXObserverAddNotification(
                newObserver, appElement, name as CFString, refcon
            )
            if err == .success {
                subscribedNotifications.insert(name)
            } else {
                DebugLog.shared.write("AXObserverAddNotification(\(name)) -> \(err.rawValue)")
            }
        }
        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(newObserver),
            .defaultMode
        )
        observer = newObserver
        return true
    }

    func stop() {
        guard let observer else { return }
        detachTimeline()
        for name in subscribedNotifications {
            AXObserverRemoveNotification(observer, appElement, name as CFString)
        }
        CFRunLoopRemoveSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )
        subscribedNotifications.removeAll()
        self.observer = nil
        self.onEvent = nil
    }

    /// Attach `childrenChanged` + `layoutChanged` to the given element.
    /// Required because `kAXChildrenChangedNotification` on the
    /// application root only fires for top-level (window) child changes,
    /// not for DOM nodes inside a window. Re-attach whenever the
    /// timeline element changes (conversation switch, window cycle).
    func attachTimeline(_ element: AXUIElement) {
        guard let observer else { return }
        if let existing = attachedTimeline, CFEqual(existing, element) { return }
        detachTimeline()

        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let notifications = [
            AXNotification.childrenChanged,
            AXNotification.layoutChanged,
        ]
        for name in notifications {
            let err = AXObserverAddNotification(
                observer, element, name as CFString, refcon
            )
            if err == .success {
                timelineSubscriptions.insert(name)
            } else {
                DebugLog.shared.write("attachTimeline(\(name)) -> \(err.rawValue)")
            }
        }
        attachedTimeline = element
        DebugLog.shared.write("attached timeline observer (subs=\(timelineSubscriptions.count))")
    }

    func detachTimeline() {
        guard let observer, let element = attachedTimeline else { return }
        for name in timelineSubscriptions {
            AXObserverRemoveNotification(observer, element, name as CFString)
        }
        timelineSubscriptions.removeAll()
        attachedTimeline = nil
    }

    fileprivate func deliver(notification: String, element: AXUIElement) {
        guard let onEvent else { return }
        let event = AXSignalEvent(
            notification: notification,
            element: element,
            role: element.axRole,
            domClassList: element.domClassList,
            domIdentifier: element.domIdentifier
        )
        onEvent(event)
    }

    deinit { stop() }
}

/// One AX notification fired against Signal's process, with the cheap
/// attributes pre-read so callers don't roundtrip again.
struct AXSignalEvent {
    let notification: String
    let element: AXUIElement
    let role: String?
    let domClassList: [String]
    let domIdentifier: String?
}

private let axCallback: AXObserverCallback = { _, element, notification, refcon in
    guard let refcon else { return }
    let session = Unmanaged<AXSignalSession>.fromOpaque(refcon).takeUnretainedValue()
    session.deliver(notification: notification as String, element: element)
}
