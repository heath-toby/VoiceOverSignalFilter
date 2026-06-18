import ApplicationServices
import Foundation
import SignalFilterCommon

/// Data extracted from one `module-message__container` row.
struct ParsedMessageRow {
    enum Direction { case incoming, outgoing, unknown }
    let uuid: String
    let direction: Direction
    let text: String?
    let author: String?
}

enum TimelineParser {
    /// Locate Signal's `module-timeline__messages` element by descending
    /// from `root`. Bounded so a malformed tree won't hang the helper.
    static func findTimeline(under root: AXUIElement) -> AXUIElement? {
        axFirstDescendant(root, maxNodes: 6000) {
            $0.hasClass(SignalDOMMarkers.Class.timelineMessages)
        }
    }

    /// Locate the nearest `module-message__container` row at or above
    /// `element` (the AX event source).
    static func messageRow(at element: AXUIElement) -> AXUIElement? {
        axFirstAncestor(element) { $0.hasClass(SignalDOMMarkers.Class.messageContainer) }
    }

    /// Locate the active `conversation-<id>` ancestor.
    static func conversationID(near element: AXUIElement) -> String? {
        let prefix = SignalDOMMarkers.IDPrefix.conversation
        if let id = element.domIdentifier, id.hasPrefix(prefix) {
            return String(id.dropFirst(prefix.count))
        }
        for ancestor in axAncestors(element) {
            if let id = ancestor.domIdentifier, id.hasPrefix(prefix) {
                return String(id.dropFirst(prefix.count))
            }
        }
        return nil
    }

    /// Pull the message uuid out of `id=message-accessibility-contents:<uuid>`.
    static func messageUUID(of row: AXUIElement) -> String? {
        guard let id = row.domIdentifier else { return nil }
        let prefix = SignalDOMMarkers.IDPrefix.messageContents
        guard id.hasPrefix(prefix) else { return nil }
        return String(id.dropFirst(prefix.count))
    }

    static func direction(of row: AXUIElement) -> ParsedMessageRow.Direction {
        let classes = row.domClassList
        if classes.contains(where: { $0.contains(SignalDOMMarkers.Class.outgoingSuffix) }) {
            return .outgoing
        }
        if classes.contains(where: { $0.contains(SignalDOMMarkers.Class.incomingSuffix) }) {
            return .incoming
        }
        return .unknown
    }

    /// Walk down the row looking for the clean message-body element. If
    /// not found, fall back to the row's `aria-describedby` text.
    static func messageText(of row: AXUIElement) -> String? {
        if let body = axFirstDescendant(row, maxNodes: 400, where: {
            $0.hasClass(SignalDOMMarkers.Class.messageText)
        }) {
            if let text = nonEmpty(body.axValueString) { return text }
            if let text = nonEmpty(body.axDescription) { return text }
            // Final fallback: concatenate descendant descriptions.
            let assembled = gatherText(body)
            if !assembled.isEmpty { return assembled }
        }
        return nonEmpty(row.axDescription)
    }

    /// Author appears in groups via `module-message__author`. Returns nil
    /// in 1:1 conversations (where Signal hides the author entirely).
    static func messageAuthor(of row: AXUIElement) -> String? {
        guard let author = axFirstDescendant(row, maxNodes: 400, where: {
            $0.hasClass(SignalDOMMarkers.Class.messageAuthor)
        }) else { return nil }
        let raw = nonEmpty(author.axValueString)
            ?? nonEmpty(author.axDescription)
            ?? nonEmpty(author.axTitle)
        guard let raw else { return nil }
        let cleaned = ContactNameCleaner.clean(raw)
        return cleaned.isEmpty ? nil : cleaned
    }

    static func parseRow(_ row: AXUIElement) -> ParsedMessageRow? {
        guard let uuid = messageUUID(of: row) else { return nil }
        return ParsedMessageRow(
            uuid: uuid,
            direction: direction(of: row),
            text: messageText(of: row),
            author: messageAuthor(of: row)
        )
    }

    /// Iterate the last `n` `module-message__container` rows in the
    /// timeline (closest to the bottom first). The Orca port scans the
    /// trailing 4-8 children; we do the same to keep work bounded.
    static func trailingMessageRows(in timeline: AXUIElement, limit: Int = 8) -> [AXUIElement] {
        let children = timeline.axChildren
        var rows: [AXUIElement] = []
        for child in children.reversed() {
            // The row IS the child in most renders, but Signal sometimes
            // wraps it; peek one level deeper if needed.
            if child.hasClass(SignalDOMMarkers.Class.messageContainer) {
                rows.append(child)
            } else if let descendant = axFirstDescendant(child, maxNodes: 30, where: {
                $0.hasClass(SignalDOMMarkers.Class.messageContainer)
            }) {
                rows.append(descendant)
            }
            if rows.count >= limit { break }
        }
        return rows.reversed()  // oldest -> newest, matching scan order
    }

    private static func nonEmpty(_ s: String?) -> String? {
        guard let s = s?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty
        else { return nil }
        return s
    }

    private static func gatherText(_ element: AXUIElement, maxDepth: Int = 6) -> String {
        var pieces: [String] = []
        collect(element, depth: 0, maxDepth: maxDepth, into: &pieces)
        return pieces.joined(separator: " ")
    }

    private static func collect(_ element: AXUIElement, depth: Int, maxDepth: Int, into pieces: inout [String]) {
        guard depth <= maxDepth else { return }
        if let value = nonEmpty(element.axValueString) { pieces.append(value); return }
        if let desc = nonEmpty(element.axDescription) { pieces.append(desc); return }
        for child in element.axChildren {
            collect(child, depth: depth + 1, maxDepth: maxDepth, into: &pieces)
        }
    }
}
