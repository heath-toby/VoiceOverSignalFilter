import Foundation

/// Cleans contact / sender names that come through Signal's AX bridge
/// with Unicode bidi isolates and accessibility-status suffixes
/// glued onto them — e.g. "⁨Isabelle⁩ This person is in your contacts."
/// becomes "Isabelle".
enum ContactNameCleaner {
    // Unicode bidi control characters Signal wraps names in.
    private static let bidiControls: Set<Character> = [
        "\u{2066}", // LRI
        "\u{2067}", // RLI
        "\u{2068}", // FSI — opens the isolated contact name
        "\u{2069}", // PDI — closes it
        "\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}",
        "\u{200E}", "\u{200F}",
    ]

    /// Suffix phrases the conversation header tacks onto the contact name.
    /// Order matters: longest, most specific first.
    private static let knownSuffixes: [String] = [
        " This person is in your contacts.",
        " This person is in your contacts",
        " This conversation is end-to-end encrypted.",
        " This conversation is end-to-end encrypted",
        " Verified",
        " Unverified",
    ]

    static func clean(_ raw: String) -> String {
        // 1. Preferred path: when bidi isolates wrap the name, take what's
        //    between the first U+2068 and the following U+2069.
        if let start = raw.firstIndex(of: "\u{2068}") {
            let inner = raw[raw.index(after: start)...]
            if let end = inner.firstIndex(of: "\u{2069}") {
                let name = String(inner[..<end])
                return finalize(name)
            }
        }

        // 2. Fallback: strip bidi controls and drop known suffixes.
        let stripped = String(raw.filter { !bidiControls.contains($0) })
        var trimmed = stripped
        for suffix in knownSuffixes {
            if let range = trimmed.range(of: suffix) {
                trimmed = String(trimmed[..<range.lowerBound])
            }
        }
        return finalize(trimmed)
    }

    private static func finalize(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
