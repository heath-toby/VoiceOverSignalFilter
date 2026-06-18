import Foundation

/// Pure formatters for the strings VoiceOver will speak. Mirrors the
/// `_build_*` helpers in `signal_filter/interceptor.py` from the Orca
/// port, but with the NVDA-port wording for "Message received:" in 1:1
/// chats.
enum AnnouncementFormatter {
    static func messageSent() -> String { "Message sent." }

    /// 1:1 chats: "Message received: {text}".
    /// Group chats: "{author}: {text}".
    static func incomingMessage(text: String?, author: String?) -> String {
        let body = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let author = author?.trimmingCharacters(in: .whitespacesAndNewlines),
           !author.isEmpty {
            if body.isEmpty { return "Message received from \(author)." }
            return "\(author): \(body)"
        }
        if body.isEmpty { return "Message received." }
        return "Message received: \(body)"
    }

    static func typingStarted(names: [String]) -> String? {
        let names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                         .filter { !$0.isEmpty }
        switch names.count {
        case 0:
            return "Someone is typing."
        case 1:
            return "\(names[0]) is typing."
        case 2:
            return "\(names[0]) and \(names[1]) are typing."
        case 3:
            return "\(names[0]), \(names[1]) and \(names[2]) are typing."
        default:
            return "\(names[0]) and others are typing."
        }
    }

    static func typingStopped(names: [String]) -> String? {
        let names = names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                         .filter { !$0.isEmpty }
        switch names.count {
        case 0:
            return "Stopped typing."
        case 1:
            return "\(names[0]) stopped typing."
        case 2:
            return "\(names[0]) and \(names[1]) stopped typing."
        default:
            return "\(names[0]) and others stopped typing."
        }
    }
}
