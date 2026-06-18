import Foundation

/// Bounded per-conversation cache of "we've already announced this
/// message" UUIDs. Mirrors `_is_duplicate` / `_remember` in the Orca
/// port. UUIDs are inserted in scan order; when the cache exceeds
/// `capacity` for a conversation, the oldest UUIDs fall off.
final class MessageDedupCache {
    private struct ConversationCache {
        var order: [String] = []
        var set: Set<String> = []
    }

    private var caches: [String: ConversationCache] = [:]
    private let capacity: Int

    init(capacity: Int = 500) {
        self.capacity = capacity
    }

    func contains(uuid: String, conversation: String) -> Bool {
        caches[conversation]?.set.contains(uuid) ?? false
    }

    func insert(uuid: String, conversation: String) {
        var cache = caches[conversation] ?? ConversationCache()
        guard cache.set.insert(uuid).inserted else { return }
        cache.order.append(uuid)
        if cache.order.count > capacity {
            let drop = cache.order.removeFirst()
            cache.set.remove(drop)
        }
        caches[conversation] = cache
    }

    func reset(conversation: String) {
        caches[conversation] = nil
    }
}
