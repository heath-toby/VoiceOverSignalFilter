import ApplicationServices
import AppKit
import Foundation
import SignalFilterCommon

/// The brain of the helper. Consumes AX notifications from `AXSignalSession`,
/// keeps track of which `conversation-<id>` is focused, locates Signal's
/// `module-timeline__messages` element, scans its trailing rows on each
/// debounced mutation, and routes each row through dedup / formatting /
/// speaker. Mirrors the `_do_scan` / `_handle_new_messages` flow in the
/// Orca port's `interceptor.py`.
final class TimelineScanner {
    private weak var session: AXSignalSession?
    private let speaker: VoiceOverSpeaker
    private let settings: SettingsStore
    private let dedup = MessageDedupCache()
    private let state = ConversationStateStore()
    private let debouncer = Debouncer(delay: 0.18, maxWait: 0.5)
    private lazy var typing = TypingStateMachine(state: state)
    private var cachedTimeline: AXUIElement?
    private var typingRowSnapshot: (uuid: String, names: [String])?
    private var heartbeat: DispatchSourceTimer?

    init(session: AXSignalSession,
         speaker: VoiceOverSpeaker = .shared,
         settings: SettingsStore = .shared) {
        self.session = session
        self.speaker = speaker
        self.settings = settings
        self.typing.speaker = speaker
        self.typing.settings = settings
        self.typing.presenceProbe = { [weak self] in self?.typingBubblePresent() ?? false }
    }

    /// Plug into the AX session. Every notification flows through here.
    func handle(_ event: AXSignalEvent) {
        switch event.notification {
        case AXNotification.focusedUIElementChanged,
             AXNotification.focusedWindowChanged,
             AXNotification.windowCreated,
             AXNotification.mainWindowChanged:
            // updateConversation invalidates the timeline only when the
            // conversation actually changes; no need to invalidate on every
            // focus tick that VoiceOver fires while scanning the tree.
            updateConversation(from: event.element)
            debouncer.schedule { [weak self] in self?.scan(trigger: event.notification) }

        case AXNotification.childrenChanged,
             AXNotification.layoutChanged:
            debouncer.schedule { [weak self] in self?.scan(trigger: event.notification) }

        case AXNotification.valueChanged:
            // Future: feed compose-input value changes into OutgoingDetector.
            break

        default:
            break
        }
    }

    /// Called once on attach to prime current state.
    func bootstrap() {
        guard let session else { return }
        if let focused = session.appElement.axFocusedUIElement {
            updateConversation(from: focused)
        }
        scan(trigger: "bootstrap")
        startHeartbeat()
    }

    /// Chromium on macOS does not deliver AX mutation notifications for
    /// DOM changes inside the web area unless interaction also moves
    /// focus. Without a steady poll, a message arriving while the user
    /// sits still goes unnoticed until the next keystroke. A 1 s timer
    /// keeps us within one beat of any change.
    private func startHeartbeat() {
        heartbeat?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0, leeway: .milliseconds(200))
        timer.setEventHandler { [weak self] in
            self?.scan(trigger: "heartbeat")
        }
        timer.resume()
        heartbeat = timer
    }

    deinit {
        heartbeat?.cancel()
    }

    // MARK: - Conversation tracking

    private func updateConversation(from element: AXUIElement) {
        let convo = TimelineParser.conversationID(near: element)
        // Sticky behaviour: a nil reading just means focus is on a
        // non-conversation element (search bar, contact list, header
        // buttons). Don't drop the last known conversation — that would
        // cancel an active typing-state-machine and bump the epoch,
        // suppressing the matching "stopped typing" announcement.
        guard let convo else { return }
        if state.switchTo(convo) {
            DebugLog.shared.write("conversation switched to \(convo)")
            typing.cancel(announceStopped: false)
            typingRowSnapshot = nil
            invalidateTimeline()
        }
    }

    // MARK: - Timeline discovery (with validation)

    private func invalidateTimeline() {
        cachedTimeline = nil
        session?.detachTimeline()
    }

    private func currentTimeline() -> AXUIElement? {
        if let cached = cachedTimeline {
            // axRole returns nil for a dead AXUIElement — that's our cheap
            // staleness check.
            if cached.axRole != nil { return cached }
            cachedTimeline = nil
            session?.detachTimeline()
        }
        guard let session else { return nil }
        let timeline = TimelineParser.findTimeline(under: session.appElement)
        cachedTimeline = timeline
        if let timeline {
            session.attachTimeline(timeline)
        } else {
            DebugLog.shared.write("currentTimeline: not found")
        }
        return timeline
    }

    private func typingBubblePresent() -> Bool {
        guard let timeline = currentTimeline() else { return false }
        return findTypingBubble(in: timeline) != nil
    }

    /// Look for the typing bubble. Tries cheap paths first; falls back
    /// to a broad sweep of Signal's whole AX tree because some renders
    /// place the bubble in a subtree well-separated from the message
    /// list.
    private func findTypingBubble(in timeline: AXUIElement) -> AXUIElement? {
        // 1. Fast path: timeline's direct children + their descendants.
        for child in timeline.axChildren.reversed().prefix(12) {
            if matchesTyping(child) { return logTypingHit(child, where: "timeline-child") }
            if let descendant = axFirstDescendant(child, maxNodes: 120, where: matchesTyping) {
                return logTypingHit(descendant, where: "timeline-child-descendant")
            }
        }
        // 2. Sibling-of-list fallback (one level up).
        if let parent = timeline.axParent {
            for sibling in parent.axChildren {
                if matchesTyping(sibling) { return logTypingHit(sibling, where: "timeline-sibling") }
                if let descendant = axFirstDescendant(sibling, maxNodes: 120, where: matchesTyping) {
                    return logTypingHit(descendant, where: "timeline-sibling-descendant")
                }
            }
        }
        // 3. Broad sweep across the whole Signal AX tree. Expensive but
        // bounded; only runs when the cheap paths above missed.
        if let session,
           let found = axFirstDescendant(session.appElement, maxNodes: 8000, where: matchesTyping) {
            return logTypingHit(found, where: "broad-sweep")
        }
        return nil
    }

    private func logTypingHit(_ element: AXUIElement, where path: String) -> AXUIElement {
        let classes = element.domClassList.joined(separator: " ")
        let role = element.axRole ?? "?"
        DebugLog.shared.write("typing-bubble (\(path)) \(role) class=[\(classes)]")
        return element
    }

    private func matchesTyping(_ element: AXUIElement) -> Bool {
        element.domClassList.contains { $0.lowercased().contains("typing") }
    }

    // MARK: - Typing names

    private func collectTypingNames(from bubble: AXUIElement) -> [String] {
        var names: [String] = []
        var sawOverflow = false
        // Walk the entire subtree under the bubble looking for avatar
        // children and the overflow marker.
        var stack: [AXUIElement] = [bubble]
        var visited = 0
        while let node = stack.popLast(), visited < 200 {
            visited += 1
            let classes = node.domClassList
            if classes.contains(where: { $0.contains(SignalDOMMarkers.Class.typingOverflowSuffix) }) {
                sawOverflow = true
                continue
            }
            if classes.contains(SignalDOMMarkers.Class.typingAvatarSpacer) {
                continue
            }
            if classes.contains(SignalDOMMarkers.Class.typingAvatar) {
                if let name = bestName(of: node) { names.append(name) }
                continue
            }
            stack.append(contentsOf: node.axChildren)
        }
        if names.isEmpty {
            // 1:1 conversation: pull the contact name from the header.
            if let header = currentHeaderName() {
                names.append(header)
            }
        }
        if sawOverflow { names.append("others") }
        return names
    }

    private func bestName(of element: AXUIElement) -> String? {
        let candidates = [element.axTitle, element.axValueString, element.axDescription]
        for c in candidates {
            guard let raw = c else { continue }
            let cleaned = ContactNameCleaner.clean(raw)
            if !cleaned.isEmpty { return cleaned }
        }
        return nil
    }

    private func currentHeaderName() -> String? {
        guard let session else { return nil }
        // Try the exact title class first, then the clickable header
        // (which has the contact name as its accessible name), then any
        // class containing "ConversationHeader".
        let predicates: [(String, (AXUIElement) -> Bool)] = [
            ("title", { $0.hasClass(SignalDOMMarkers.Class.conversationHeaderTitle) }),
            ("clickable", { $0.hasClass(SignalDOMMarkers.Class.conversationHeaderClickable) }),
            ("any", { $0.domClassList.contains(where: { $0.contains("ConversationHeader") }) }),
        ]
        for (label, predicate) in predicates {
            if let found = axFirstDescendant(session.appElement, maxNodes: 5000, where: predicate),
               let name = bestName(of: found) {
                DebugLog.shared.write("currentHeaderName: \(label) -> \(name)")
                return name
            }
        }
        DebugLog.shared.write("currentHeaderName: no header found")
        return nil
    }

    // MARK: - Scan

    private func scan(trigger: String) {
        guard let convo = state.currentConversation else {
            DebugLog.shared.write("scan(\(trigger)): no current conversation")
            return
        }
        guard let timeline = currentTimeline() else {
            DebugLog.shared.write("scan(\(trigger)): no timeline yet")
            return
        }

        // -- Typing detection ----------------------------------------------
        if let bubble = findTypingBubble(in: timeline) {
            let names = collectTypingNames(from: bubble)
            let bubbleUUID = bubble.domIdentifier ?? names.joined(separator: ",")
            let snapshot = (uuid: bubbleUUID, names: names)
            if typingRowSnapshot?.uuid != snapshot.uuid
                || typingRowSnapshot?.names != snapshot.names {
                typingRowSnapshot = snapshot
                typing.start(conversationID: convo, names: names)
            }
        } else if typingRowSnapshot != nil {
            typingRowSnapshot = nil
        }

        // -- Messages ------------------------------------------------------
        let rows = TimelineParser.trailingMessageRows(in: timeline, limit: 8)
        if rows.isEmpty {
            // The cached element might still be valid but the children
            // attribute may have lagged behind. Invalidate and try once
            // more on the next event.
            invalidateTimeline()
            DebugLog.shared.write("scan(\(trigger)): 0 rows — invalidating timeline cache")
            return
        }

        let primed = state.isPrimed(convo)
        var newCount = 0
        var skippedDupes = 0
        var skippedNoUUID = 0
        var noUUIDClassSamples: [String] = []

        for row in rows {
            guard let parsed = TimelineParser.parseRow(row) else {
                skippedNoUUID += 1
                if noUUIDClassSamples.count < 3 {
                    let classes = row.domClassList.joined(separator: " ")
                    let role = row.axRole ?? "?"
                    noUUIDClassSamples.append("\(role)[\(classes)]")
                }
                continue
            }
            if dedup.contains(uuid: parsed.uuid, conversation: convo) {
                skippedDupes += 1
                continue
            }
            dedup.insert(uuid: parsed.uuid, conversation: convo)

            if !primed { continue }
            newCount += 1
            announce(parsed)
        }

        if skippedNoUUID > 0 {
            // Almost always the typing bubble, but log so we can confirm
            // when the wording fails to fire.
            DebugLog.shared.write("noUUID rows: \(noUUIDClassSamples.joined(separator: " | "))")
        }

        if !primed {
            state.markPrimed(convo)
            DebugLog.shared.write("primed \(convo) (\(rows.count) rows visible)")
        }

        if SettingsStore.shared.debugLogging {
            DebugLog.shared.write(
                "scan(\(trigger)) convo=\(convo) rows=\(rows.count) " +
                "new=\(newCount) dup=\(skippedDupes) noUUID=\(skippedNoUUID) " +
                "typing=\(typingRowSnapshot?.names.joined(separator: ",") ?? "-")"
            )
        }

        if newCount > 0 {
            typing.noteMessageArrived()
        }
    }

    private func announce(_ row: ParsedMessageRow) {
        guard settings.masterEnabled else { return }
        switch row.direction {
        case .outgoing:
            if settings.announceSent {
                speaker.say(AnnouncementFormatter.messageSent())
            }
        case .incoming, .unknown:
            if settings.announceReceived {
                let line = AnnouncementFormatter.incomingMessage(text: row.text, author: row.author)
                speaker.say(line)
            }
        }
    }
}
