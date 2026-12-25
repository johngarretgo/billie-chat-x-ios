//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation
import Synchronization

/// Remembers on this device which chats were read, for chats whose SDK count stays stuck.
///
/// With threads on, the SDK ignores a receipt on a thread reply for the chat's own count, and the server drops any
/// receipt that repeats or goes behind the one it has. So no receipt can clear such a count: it is left out instead.
nonisolated enum BillieReadMarks {
    struct Counts: Codable, Equatable {
        var messages: UInt = 0
        var mentions: UInt = 0
        var notifications: UInt = 0
    }
    
    struct Mark: Codable, Equatable {
        /// When the newest event was sent, at the time the chat was read.
        var date: Date
        /// What the SDK still counted then.
        var stuck: Counts
    }
    
    /// Posted with the chat's ID after it was marked.
    static let changed = Notification.Name("billieReadMarksChanged")
    
    private static let key = "billie.readMarks.v1"
    private static let marks = Mutex<[String: Mark]>(load())
    
    static func set(roomID: String, date: Date, stuck: Counts) {
        marks.withLock { marks in
            marks[roomID] = Mark(date: date, stuck: stuck)
            save(marks)
        }
        NotificationCenter.default.post(name: changed, object: nil, userInfo: ["roomID": roomID])
    }
    
    /// The counts to show for a chat, given what the SDK counts.
    static func visibleCounts(roomID: String, counted: Counts, lastMessageDate: Date?) -> Counts {
        marks.withLock { marks in
            guard let mark = marks[roomID] else { return counted }
            let (visible, newMark) = apply(mark, counted: counted, lastMessageDate: lastMessageDate)
            if newMark != mark {
                marks[roomID] = newMark
                save(marks)
            }
            return visible
        }
    }
    
    /// Nothing newer than the mark: read. Otherwise only what was added since the mark counts.
    static func apply(_ mark: Mark, counted: Counts, lastMessageDate: Date?) -> (visible: Counts, mark: Mark?) {
        // A count that went down is no longer stuck, so it mustn't hide messages that arrive later.
        let stuck = Counts(messages: min(mark.stuck.messages, counted.messages),
                           mentions: min(mark.stuck.mentions, counted.mentions),
                           notifications: min(mark.stuck.notifications, counted.notifications))
        let newMark = Mark(date: mark.date, stuck: stuck)
        if let lastMessageDate, lastMessageDate <= mark.date { return (Counts(), newMark) }
        // While the app starts, a chat can come without its last message and with counts still at zero. That says nothing
        // about the mark, so it stays: dropping it made the chat unread again after every restart.
        let visible = Counts(messages: counted.messages - stuck.messages,
                             mentions: counted.mentions - stuck.mentions,
                             notifications: counted.notifications - stuck.notifications)
        guard lastMessageDate != nil else { return (visible, mark) }
        return (visible, stuck == Counts() ? nil : newMark)
    }
    
    private static func load() -> [String: Mark] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Mark].self, from: $0) } ?? [:]
    }
    
    private static func save(_ marks: [String: Mark]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(marks), forKey: key)
    }
}
