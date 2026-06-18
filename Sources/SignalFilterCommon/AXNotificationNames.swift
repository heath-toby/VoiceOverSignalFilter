import Foundation

/// AX notification names re-declared as Swift constants. The Apple headers
/// define these as `CFSTR()` macros in `AXNotificationConstants.h`, which
/// the Swift importer drops, so they're not visible as `kAX*Notification`
/// from Swift code.
public enum AXNotification {
    public static let childrenChanged = "AXChildrenChanged"
    public static let layoutChanged = "AXLayoutChanged"
    public static let windowCreated = "AXWindowCreated"
    public static let focusedUIElementChanged = "AXFocusedUIElementChanged"
    public static let focusedWindowChanged = "AXFocusedWindowChanged"
    public static let valueChanged = "AXValueChanged"
    public static let uiElementDestroyed = "AXUIElementDestroyed"
    public static let mainWindowChanged = "AXMainWindowChanged"
}
