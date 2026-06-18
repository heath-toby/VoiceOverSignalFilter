import AppKit
import Foundation
import SignalFilterCommon

/// Settings + first-run window. Used in two roles:
///
///  • Setup mode (helper launched without --attach): the window is the
///    only UI. Closing it does NOT terminate; the user uses the Quit
///    button.
///  • Attached mode (menu-bar): the same window is shown when the user
///    chooses "Settings…" from the menu bar.
///
/// Sections, top-to-bottom:
///   - Intro paragraph.
///   - Accessibility permission status + buttons.
///   - Launch-at-login status + Register/Unregister + Login Items shortcut.
///   - "Test announcement" button (triggers Automation TCC prompt on
///     first use, gives the user a clear moment to grant it).
///   - Announcement toggles (Master, Received, Sent, Typing, Typing
///     stopped, Debug log).
///   - Quit button.
final class SetupWindowController: NSWindowController, NSWindowDelegate {
    private var accessibilityStatusField: NSTextField!
    private var loginStatusField: NSTextField!
    private var loginToggleButton: NSButton!
    private var testStatusField: NSTextField!

    private var masterToggle: NSButton!
    private var receivedToggle: NSButton!
    private var sentToggle: NSButton!
    private var typingToggle: NSButton!
    private var typingStoppedToggle: NSButton!
    private var debugToggle: NSButton!

    private let settings = SettingsStore.shared

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "VoiceOver Signal Filter"
        window.center()
        window.isReleasedWhenClosed = false
        self.init(window: window)
        window.delegate = self
        buildLayout()
        refresh()
    }

    /// Setup-mode entry: takes over the Dock, brings the window forward.
    func presentForSetup() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Menu-bar entry: keep activation policy `.accessory`; show window.
    func presentFromMenuBar() {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        refresh()
    }

    // Window close is treated as "hide" — never terminate the process.
    func windowWillClose(_ notification: Notification) {}

    // MARK: - Layout

    private func buildLayout() {
        guard let contentView = window?.contentView else { return }

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 16
        stack.edgeInsets = NSEdgeInsets(top: 22, left: 22, bottom: 22, right: 22)
        stack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: contentView.topAnchor),
            stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
        ])

        let intro = NSTextField(wrappingLabelWithString:
            "VoiceOver Signal Filter announces Signal Desktop typing, sent, " +
            "and received events through VoiceOver. The watcher auto-launches " +
            "this helper whenever Signal is running."
        )
        intro.font = .systemFont(ofSize: NSFont.systemFontSize)
        stack.addArrangedSubview(intro)

        stack.addArrangedSubview(sectionHeader("Accessibility permission"))
        accessibilityStatusField = makeStatusField()
        stack.addArrangedSubview(accessibilityStatusField)
        stack.addArrangedSubview(row([
            makeButton("Open Accessibility Settings…", action: #selector(openAccessibility)),
            makeButton("Refresh", action: #selector(refreshTapped)),
        ]))

        stack.addArrangedSubview(sectionHeader("Launch at login"))
        loginStatusField = makeStatusField()
        stack.addArrangedSubview(loginStatusField)
        loginToggleButton = makeButton("Register", action: #selector(toggleLogin))
        stack.addArrangedSubview(row([
            loginToggleButton,
            makeButton("Re-register (fix stale cdhash)", action: #selector(reregisterLogin)),
            makeButton("Open Login Items Settings…", action: #selector(openLoginItems)),
        ]))

        stack.addArrangedSubview(sectionHeader("VoiceOver test announcement"))
        testStatusField = makeStatusField()
        testStatusField.stringValue = "First use shows the macOS Automation permission prompt."
        stack.addArrangedSubview(testStatusField)
        stack.addArrangedSubview(row([
            makeButton("Test announcement", action: #selector(testAnnouncement)),
            makeButton("Open Automation Settings…", action: #selector(openAutomation)),
        ]))
        stack.addArrangedSubview(row([
            makeButton("Preview \"received\" wording", action: #selector(previewReceived)),
            makeButton("Preview typing wording", action: #selector(previewTyping)),
        ]))

        stack.addArrangedSubview(sectionHeader("Announcements"))
        masterToggle = makeCheckbox("Master enable", action: #selector(masterChanged))
        receivedToggle = makeCheckbox("Announce received messages", action: #selector(receivedChanged))
        sentToggle = makeCheckbox("Announce \"Message sent.\"", action: #selector(sentChanged))
        typingToggle = makeCheckbox("Announce when someone is typing", action: #selector(typingChanged))
        typingStoppedToggle = makeCheckbox("Announce when someone stops typing", action: #selector(typingStoppedChanged))
        debugToggle = makeCheckbox("Write debug log to ~/Library/Logs/VoiceOverSignalFilter", action: #selector(debugChanged))
        for box in [masterToggle, receivedToggle, sentToggle, typingToggle, typingStoppedToggle, debugToggle] {
            stack.addArrangedSubview(box!)
        }

        stack.addArrangedSubview(NSView())
        stack.addArrangedSubview(row([makeButton("Quit", action: #selector(quitTapped))]))
    }

    private func sectionHeader(_ title: String) -> NSTextField {
        let label = NSTextField(labelWithString: title)
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 1)
        return label
    }

    private func makeStatusField() -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: "")
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        return field
    }

    private func makeButton(_ title: String, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        return button
    }

    private func makeCheckbox(_ title: String, action: Selector) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: self, action: action)
        return box
    }

    private func row(_ views: [NSView]) -> NSStackView {
        let row = NSStackView(views: views)
        row.spacing = 10
        return row
    }

    // MARK: - Status

    private func refresh() {
        let trusted = PermissionsCoordinator.isAccessibilityTrusted
        accessibilityStatusField.stringValue = trusted
            ? "Granted. The helper can attach to Signal Desktop."
            : "Not granted. Enable VoiceOver Signal Filter in System Settings, then click Refresh."

        let status = LoginItemManager.currentStatus()
        loginStatusField.stringValue = "Status: \(status.humanReadable)"
        loginToggleButton.title = status == .enabled ? "Unregister" : "Register"

        masterToggle.state = settings.masterEnabled ? .on : .off
        receivedToggle.state = settings.announceReceived ? .on : .off
        sentToggle.state = settings.announceSent ? .on : .off
        typingToggle.state = settings.announceTyping ? .on : .off
        typingStoppedToggle.state = settings.announceTypingStopped ? .on : .off
        debugToggle.state = settings.debugLogging ? .on : .off
    }

    // MARK: - Actions

    @objc private func openAccessibility() {
        PermissionsCoordinator.requestAccessibilityTrust()
        PermissionsCoordinator.openAccessibilitySettings()
    }

    @objc private func openLoginItems() {
        PermissionsCoordinator.openLoginItemsSettings()
    }

    @objc private func openAutomation() {
        PermissionsCoordinator.openAutomationSettings()
    }

    @objc private func refreshTapped() { refresh() }

    @objc private func reregisterLogin() {
        // Unregister + register in one click. Needed after every rebuild
        // during development because the watcher's cdhash changes and
        // launchd's LWCR blocks the spawn until the registration is
        // refreshed.
        _ = LoginItemManager.unregister()
        let result = LoginItemManager.register()
        switch result {
        case .success: refresh()
        case .failure(let error):
            let alert = NSAlert()
            alert.messageText = "Could not re-register login item"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    @objc private func toggleLogin() {
        let result: Result<LoginItemManager.Status, Error>
        switch LoginItemManager.currentStatus() {
        case .enabled:
            result = LoginItemManager.unregister()
        default:
            result = LoginItemManager.register()
        }
        switch result {
        case .success: refresh()
        case .failure(let error):
            let alert = NSAlert()
            alert.messageText = "Could not change login-item status"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    @objc private func testAnnouncement() {
        let result = VoiceOverSpeaker.shared.sayAndWait("VoiceOver Signal Filter is ready.")
        switch result {
        case .success:
            testStatusField.stringValue = "Sent. If you heard VoiceOver speak, Automation is granted."
        case .failure(.compileFailed):
            testStatusField.stringValue = "Could not compile the AppleScript. (Unexpected.)"
        case .failure(.applescript(let message, let number)):
            testStatusField.stringValue = "Failed (#\(number)): \(message). Grant Automation in Settings, then try again."
        }
    }

    @objc private func previewReceived() {
        // Audibly demonstrate both 1:1 and group received-message wording.
        let oneOnOne = AnnouncementFormatter.incomingMessage(text: "Hello there.", author: nil)
        let group = AnnouncementFormatter.incomingMessage(text: "Are you joining the call?", author: "Alice")
        VoiceOverSpeaker.shared.say(oneOnOne)
        VoiceOverSpeaker.shared.say(group)
    }

    @objc private func previewTyping() {
        // Speak just the single-typer form. The preview burst-fire variant
        // used to send five announcements in <50 ms, which on the macOS 27
        // developer builds reliably crashed VoiceOver with NSRangeException.
        if let text = AnnouncementFormatter.typingStarted(names: ["Alice"]) {
            VoiceOverSpeaker.shared.say(text)
        }
        if let text = AnnouncementFormatter.typingStopped(names: ["Alice"]) {
            VoiceOverSpeaker.shared.say(text)
        }
    }

    @objc private func masterChanged() { settings.masterEnabled = masterToggle.state == .on }
    @objc private func receivedChanged() { settings.announceReceived = receivedToggle.state == .on }
    @objc private func sentChanged() { settings.announceSent = sentToggle.state == .on }
    @objc private func typingChanged() { settings.announceTyping = typingToggle.state == .on }
    @objc private func typingStoppedChanged() { settings.announceTypingStopped = typingStoppedToggle.state == .on }
    @objc private func debugChanged() { settings.debugLogging = debugToggle.state == .on }

    @objc private func quitTapped() { NSApp.terminate(nil) }
}
