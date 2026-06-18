import ApplicationServices
import Foundation
import SignalFilterCommon

/// Tracks the typing-indicator lifecycle per conversation. Start is
/// event-driven (a mutation event whose source carries a typing class
/// fires `start()` immediately). Stop is polled — Signal doesn't emit a
/// clean "typing removed" event, so we re-check the timeline every
/// `pollInterval` and announce stopped after two consecutive absent
/// polls AND a quiet window of >2s with no new messages.
final class TypingStateMachine {
    private let pollInterval: TimeInterval = 1.2
    private let quietWindow: TimeInterval = 2.0

    weak var state: ConversationStateStore?
    var speaker: VoiceOverSpeaker = .shared
    var settings: SettingsStore = .shared
    var presenceProbe: (() -> Bool)?

    private var activeConversation: String?
    private var activeNames: [String] = []
    private var consecutiveAbsentPolls = 0
    private var pollEpoch = 0
    private var pollTimer: DispatchSourceTimer?

    init(state: ConversationStateStore) {
        self.state = state
    }

    /// Called when an AX mutation surfaces a typing-bubble element.
    func start(conversationID: String, names: [String]) {
        guard let state else { return }
        guard state.currentConversation == nil || state.currentConversation == conversationID
        else { return }
        if activeConversation == conversationID,
           activeNames == names {
            return
        }
        activeConversation = conversationID
        activeNames = names
        consecutiveAbsentPolls = 0

        if settings.masterEnabled, settings.announceTyping,
           let text = AnnouncementFormatter.typingStarted(names: names) {
            speaker.say(text)
        }
        schedulePoll()
    }

    /// Called by `TimelineScanner` whenever it finishes a scan (so we
    /// know a real message just landed and the typing indicator legitimately
    /// went away as a consequence — silence the "stopped typing" voice).
    func noteMessageArrived() {
        consecutiveAbsentPolls = 0
        state?.notedNewMessage(in: activeConversation ?? "")
        if presenceProbe?() == false {
            // Message arrived AND typing indicator is gone → end silently.
            cancel(announceStopped: false)
        }
    }

    /// Called on conversation switch or helper shutdown.
    func cancel(announceStopped: Bool) {
        pollTimer?.cancel()
        pollTimer = nil
        let names = activeNames
        let convo = activeConversation
        activeConversation = nil
        activeNames = []
        consecutiveAbsentPolls = 0
        pollEpoch &+= 1
        if announceStopped, !names.isEmpty, convo != nil,
           settings.masterEnabled, settings.announceTypingStopped,
           let text = AnnouncementFormatter.typingStopped(names: names) {
            speaker.say(text)
        }
    }

    // MARK: -

    private func schedulePoll() {
        pollTimer?.cancel()
        pollEpoch &+= 1
        let epochAtStart = pollEpoch
        let conversationAtStart = state?.epoch ?? 0
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + pollInterval, repeating: pollInterval)
        timer.setEventHandler { [weak self] in
            self?.poll(epochAtStart: epochAtStart, conversationAtStart: conversationAtStart)
        }
        timer.resume()
        pollTimer = timer
    }

    private func poll(epochAtStart: Int, conversationAtStart: Int) {
        guard let state else { return cancel(announceStopped: false) }
        guard epochAtStart == pollEpoch,
              conversationAtStart == state.epoch,
              activeConversation != nil else {
            pollTimer?.cancel()
            pollTimer = nil
            return
        }

        let typingPresent = presenceProbe?() ?? false
        if typingPresent {
            consecutiveAbsentPolls = 0
            return
        }
        consecutiveAbsentPolls += 1
        guard consecutiveAbsentPolls >= 2 else { return }

        let quiet = state.secondsSinceLastMessage(in: activeConversation!)
        if quiet >= quietWindow {
            cancel(announceStopped: true)
        }
    }
}
