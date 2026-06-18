import AppKit
import Foundation
import SignalFilterCommon

/// Owns the helper's `NSStatusItem`. Lifetime is bounded by the helper
/// process: the item appears the moment we attach to Signal and goes
/// away when the helper exits.
final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    weak var delegate: MenuBarControllerDelegate?

    func install() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            // Use a template SF Symbol so the icon adapts to light/dark
            // menu bars. The accessibility label is what VoiceOver reads.
            let image = NSImage(systemSymbolName: "bubble.left.and.bubble.right.fill",
                                accessibilityDescription: "VoiceOver Signal Filter")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "VoiceOver Signal Filter"
            button.setAccessibilityLabel("VoiceOver Signal Filter")
        }

        let menu = NSMenu()
        menu.addItem(makeItem(title: "Settings…", action: #selector(openSettings)))
        menu.addItem(makeItem(title: "Open log folder", action: #selector(openLogFolder)))
        menu.addItem(makeItem(title: "Dump Signal AX tree to Desktop", action: #selector(dumpTree)))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "Quit VoiceOver Signal Filter", action: #selector(quit)))
        item.menu = menu

        statusItem = item
    }

    func uninstall() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func makeItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openSettings() { delegate?.menuBarControllerDidRequestSettings(self) }

    @objc private func openLogFolder() {
        BundleLayout.ensureLogDirectory()
        NSWorkspace.shared.activateFileViewerSelecting([BundleLayout.logDirectory])
    }

    @objc private func dumpTree() { delegate?.menuBarControllerDidRequestTreeDump(self) }
    @objc private func quit() { delegate?.menuBarControllerDidRequestQuit(self) }
}

protocol MenuBarControllerDelegate: AnyObject {
    func menuBarControllerDidRequestSettings(_ controller: MenuBarController)
    func menuBarControllerDidRequestTreeDump(_ controller: MenuBarController)
    func menuBarControllerDidRequestQuit(_ controller: MenuBarController)
}
