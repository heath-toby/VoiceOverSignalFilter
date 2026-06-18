import Foundation

/// Tracks the helper's view of "which Signal conversation is active right
/// now," whether we've already silently primed it (so opening a chat with
/// many unread messages doesn't spam), and a monotonically increasing
/// epoch that callbacks can compare against to drop themselves when the
/// conversation has switched out from under them.
final class ConversationStateStore {
    private(set) var currentConversation: String?
    private(set) var epoch: Int = 0
    private var primed: Set<String> = []
    private var lastMessageAt: [String: Date] = [:]

    @discardableResult
    func switchTo(_ conversationID: String?) -> Bool {
        guard conversationID != currentConversation else { return false }
        currentConversation = conversationID
        epoch &+= 1
        return true
    }

    func isPrimed(_ conversationID: String) -> Bool {
        primed.contains(conversationID)
    }

    func markPrimed(_ conversationID: String) {
        primed.insert(conversationID)
    }

    func unprime(_ conversationID: String) {
        primed.remove(conversationID)
    }

    func notedNewMessage(in conversationID: String, at date: Date = Date()) {
        lastMessageAt[conversationID] = date
    }

    func secondsSinceLastMessage(in conversationID: String, now: Date = Date()) -> TimeInterval {
        guard let last = lastMessageAt[conversationID] else { return .infinity }
        return now.timeIntervalSince(last)
    }
}
