//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation

/// Turns typed emoticons such as `:)` into emoji when a message is sent, as Billie Chat does.
nonisolated enum Emoticons {
    static let map: [String: String] = [
        ":)": "🙂", ":-)": "🙂", ":(": "🙁", ":-(": "🙁", ":D": "😃", ":-D": "😃",
        ";)": "😉", ";-)": "😉", ":P": "😛", ":-P": "😛", ":p": "😛", ":O": "😮", ":o": "😮",
        ":'(": "😢", "<3": "❤️", "</3": "💔", ":*": "😘", ":|": "😐", "XD": "😆", "xD": "😆"
    ]
    
    /// Replaces emoticons that stand alone between spaces; leaves the text alone when it contains code.
    static func replace(in text: String, skippingCode codeSource: String?) -> String {
        if text.contains("`") || (codeSource?.contains("<code") ?? false) || text.contains("://") {
            return text
        }
        var parts = text.components(separatedBy: " ")
        for index in parts.indices {
            let part = parts[index]
            // Keep line breaks around the token.
            let core = part.trimmingCharacters(in: .newlines)
            guard let emoji = map[core] else { continue }
            parts[index] = part.replacingOccurrences(of: core, with: emoji)
        }
        return parts.joined(separator: " ")
    }
}
