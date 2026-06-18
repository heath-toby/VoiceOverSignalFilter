import ApplicationServices
import Foundation

/// Pretty-prints an accessibility subtree as one line per node. Used by the
/// Phase 1 smoke test (`SignalFilterHelper --dump <pid>`) to confirm the
/// Chromium-mac bridge surfaces `AXDOMClassList` / `AXDOMIdentifier` for
/// Signal's elements.
public struct AXTreeDumper {
    public var maxDepth: Int
    public var maxNodes: Int
    public var output: (String) -> Void

    public init(
        maxDepth: Int = 30,
        maxNodes: Int = 4000,
        output: @escaping (String) -> Void = { print($0) }
    ) {
        self.maxDepth = maxDepth
        self.maxNodes = maxNodes
        self.output = output
    }

    public func dump(_ root: AXUIElement) {
        var visited = 0
        walk(root, depth: 0, visited: &visited)
        output("--- visited \(visited) nodes (cap: \(maxNodes)) ---")
    }

    private func walk(_ element: AXUIElement, depth: Int, visited: inout Int) {
        guard visited < maxNodes, depth <= maxDepth else { return }
        visited += 1
        output(describe(element, depth: depth))
        for child in element.axChildren {
            if visited >= maxNodes { break }
            walk(child, depth: depth + 1, visited: &visited)
        }
    }

    private func describe(_ element: AXUIElement, depth: Int) -> String {
        let indent = String(repeating: "  ", count: depth)
        let role = element.axRole ?? "?"
        var parts: [String] = ["\(indent)\(role)"]
        if let id = element.domIdentifier, !id.isEmpty {
            parts.append("id=\(id)")
        }
        let classes = element.domClassList
        if !classes.isEmpty {
            parts.append("class=[\(classes.joined(separator: " "))]")
        }
        if let title = element.axTitle, !title.isEmpty {
            parts.append("title=\(truncate(title))")
        }
        if let desc = element.axDescription, !desc.isEmpty {
            parts.append("desc=\(truncate(desc))")
        }
        if let value = element.axValueString, !value.isEmpty {
            parts.append("value=\(truncate(value))")
        }
        return parts.joined(separator: " ")
    }

    private func truncate(_ s: String, limit: Int = 80) -> String {
        let trimmed = s.replacingOccurrences(of: "\n", with: " ")
        guard trimmed.count > limit else { return "\"\(trimmed)\"" }
        let cut = trimmed.prefix(limit)
        return "\"\(cut)…\""
    }
}
