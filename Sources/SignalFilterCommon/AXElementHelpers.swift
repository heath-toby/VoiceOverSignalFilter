import ApplicationServices
import Foundation

/// Thin Swift wrappers around the AXUIElement C API. Every helper returns
/// nil on attribute miss so callers don't have to thread `AXError` around.
public enum AXAttr {
    public static func string(_ element: AXUIElement, _ name: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard err == .success, let value else { return nil }
        return value as? String
    }

    public static func stringArray(_ element: AXUIElement, _ name: String) -> [String]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard err == .success, let value else { return nil }
        return value as? [String]
    }

    public static func element(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard err == .success, let value else { return nil }
        let cf = value as CFTypeRef
        guard CFGetTypeID(cf) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    public static func elements(_ element: AXUIElement, _ name: String) -> [AXUIElement] {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, name as CFString, &value)
        guard err == .success, let value else { return [] }
        return (value as? [AXUIElement]) ?? []
    }
}

/// Convenience reads against an AXUIElement.
public extension AXUIElement {
    var axRole: String? { AXAttr.string(self, kAXRoleAttribute as String) }
    var axTitle: String? { AXAttr.string(self, kAXTitleAttribute as String) }
    var axDescription: String? { AXAttr.string(self, kAXDescriptionAttribute as String) }
    var axValueString: String? { AXAttr.string(self, kAXValueAttribute as String) }
    var axChildren: [AXUIElement] { AXAttr.elements(self, kAXChildrenAttribute as String) }
    var axParent: AXUIElement? { AXAttr.element(self, kAXParentAttribute as String) }
    var axWindows: [AXUIElement] { AXAttr.elements(self, kAXWindowsAttribute as String) }
    var axFocusedWindow: AXUIElement? { AXAttr.element(self, kAXFocusedWindowAttribute as String) }
    var axFocusedUIElement: AXUIElement? { AXAttr.element(self, kAXFocusedUIElementAttribute as String) }

    /// Chromium-specific: the CSS class list of the underlying DOM node.
    var domClassList: [String] {
        AXAttr.stringArray(self, SignalDOMMarkers.AXAttribute.domClassList) ?? []
    }

    /// Chromium-specific: the DOM id (or data-testid when no id is set) of
    /// the underlying DOM node.
    var domIdentifier: String? {
        AXAttr.string(self, SignalDOMMarkers.AXAttribute.domIdentifier)
    }

    /// True if the element's class list contains `cls` exactly.
    func hasClass(_ cls: String) -> Bool {
        domClassList.contains(cls)
    }

    /// True if any class in the list contains `substring`.
    func hasClassContaining(_ substring: String) -> Bool {
        domClassList.contains { $0.contains(substring) }
    }
}

/// Walks ancestors from `element` up to (but not including) the application
/// root, yielding each parent. Capped to avoid runaway loops on malformed
/// trees.
public func axAncestors(_ element: AXUIElement, limit: Int = 64) -> AnySequence<AXUIElement> {
    AnySequence { () -> AnyIterator<AXUIElement> in
        var current: AXUIElement? = element.axParent
        var steps = 0
        return AnyIterator {
            guard steps < limit, let cur = current else { return nil }
            steps += 1
            current = cur.axParent
            return cur
        }
    }
}

/// First ancestor (or `element` itself) matching `predicate`.
public func axFirstAncestor(
    _ element: AXUIElement,
    including self: Bool = true,
    where predicate: (AXUIElement) -> Bool
) -> AXUIElement? {
    if self, predicate(element) { return element }
    for ancestor in axAncestors(element) {
        if predicate(ancestor) { return ancestor }
    }
    return nil
}

/// Depth-first descendant search, capped on visited-node count to keep AX
/// traversal bounded on a large tree like Signal's timeline.
public func axFirstDescendant(
    _ element: AXUIElement,
    maxNodes: Int = 5000,
    where predicate: (AXUIElement) -> Bool
) -> AXUIElement? {
    var stack: [AXUIElement] = [element]
    var visited = 0
    while let node = stack.popLast(), visited < maxNodes {
        visited += 1
        if predicate(node) { return node }
        stack.append(contentsOf: node.axChildren.reversed())
    }
    return nil
}
