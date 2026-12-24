//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Spaces hidden from the Spaces list, shared with Billie Chat's sidebar (`com.bechat.hidden_sidebar_items`, `{ rooms: [...] }`).
@Observable
final class BillieHiddenSpaces {
    static let shared = BillieHiddenSpaces()
    static let type = "com.bechat.hidden_sidebar_items"

    private(set) var ids = Set<String>()

    func load() async {
        ids = Set((await BillieAccount.shared.accountDataObject(Self.type))?["rooms"] as? [String] ?? [])
    }

    func setHidden(_ isHidden: Bool, spaceID: String) async {
        if isHidden { ids.insert(spaceID) } else { ids.remove(spaceID) }
        // Re-read so a chat hidden in Billie Chat meanwhile isn't lost.
        var rooms = (await BillieAccount.shared.accountDataObject(Self.type))?["rooms"] as? [String] ?? []
        rooms.removeAll { $0 == spaceID }
        if isHidden { rooms.append(spaceID) }
        await BillieAccount.shared.setAccountData(Self.type, object: ["rooms": rooms])
    }
}

extension SpaceServiceFilter {
    /// The space's rooms including those in its sub-spaces. The SDK gives a top-level space only its direct
    /// children, and each sub-space everything below it.
    func allRoomIDs(in filters: [SpaceServiceFilter]) -> Set<String> {
        guard level == 0 else { return descendants }
        return filters
            .filter { $0.level == 1 && descendants.contains($0.room.id) }
            .reduce(into: descendants) { $0.formUnion($1.descendants) }
    }
}

enum BillieSpaceUnread {
    /// The chat to open from a space: its newest unread (not muted) chat, if any.
    static func nextUnreadRoomID(in descendants: Set<String>, summaries: [RoomSummary]) -> String? {
        summaries
            .filter { descendants.contains($0.id) && !$0.isSpace && $0.isJoined }
            .filter { $0.isMarkedUnread || (!$0.isMuted && ($0.hasUnreadNotifications || $0.hasUnreadMentions)) }
            .max { ($0.lastMessageDate ?? .distantPast) < ($1.lastMessageDate ?? .distantPast) }?
            .id
    }

    static func unreadCount(in descendants: Set<String>, summaries: [RoomSummary]) -> Int {
        summaries.filter { descendants.contains($0.id) && !$0.isSpace && $0.isJoined && ($0.isMarkedUnread || (!$0.isMuted && ($0.hasUnreadNotifications || $0.hasUnreadMentions))) }.count
    }
}
