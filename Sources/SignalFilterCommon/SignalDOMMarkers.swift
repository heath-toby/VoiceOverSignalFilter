import Foundation

/// Static strings used to recognize Signal Desktop UI elements through
/// Chromium's macOS accessibility bridge. Sourced from the Orca/NVDA Signal
/// Filter add-ons and verified against the current Signal-Desktop source.
public enum SignalDOMMarkers {
    public enum BundleID {
        public static let stable = "org.whispersystems.signal-desktop"
        public static let beta = "org.whispersystems.signal-desktop-beta"
        public static let all: Set<String> = [stable, beta]
    }

    /// Chromium-specific NSAccessibility attribute names. Not declared in
    /// AppKit headers — query them by string.
    public enum AXAttribute {
        public static let domClassList = "AXDOMClassList"
        public static let domIdentifier = "AXDOMIdentifier"
    }

    /// CSS classes Signal renders on its conversation UI. Exposed to AX
    /// clients via `AXDOMClassList`.
    public enum Class {
        public static let timelineMessages = "module-timeline__messages"
        public static let messageContainer = "module-message__container"
        public static let messageText = "module-message__text"
        public static let messageAuthor = "module-message__author"

        public static let incomingSuffix = "--incoming"
        public static let outgoingSuffix = "--outgoing"

        public static let typingAnimation = "module-typing-animation"
        public static let typingBubble = "module-message--typing-bubble"
        public static let typingGroup = "module-message--group"
        public static let typingAvatar = "module-message__typing-avatar"
        public static let typingAvatarSpacer = "module-message__typing-avatar-spacer"
        public static let typingAvatarContainer = "module-message__author-avatar-container--typing"
        public static let typingOverflowSuffix = "--overflow-count"

        public static let conversationHeaderTitle = "module-ConversationHeader__header__info__title"
        public static let conversationHeaderClickable = "module-ConversationHeader__header--clickable"
    }

    /// DOM id prefixes Signal assigns to stable structural anchors.
    public enum IDPrefix {
        public static let messageContents = "message-accessibility-contents:"
        public static let messageLabel = "message-accessibility-label:"
        public static let messageDescription = "message-accessibility-description:"
        public static let conversation = "conversation-"
    }

    /// `data-testid` values surfaced through the Chromium bridge (typically
    /// via `AXDOMIdentifier` when no DOM id is set).
    public enum TestID {
        public static let compositionInput = "CompositionInput"
    }
}
