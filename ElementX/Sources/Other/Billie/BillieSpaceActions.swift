//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Billie Chat X for Mac: what a space's right-click and ⋯ menus do, as in Billie Chat for Mac.
enum BillieSpaceActions {
    /// Marks every unread chat in the space (and its sub-spaces) as read.
    static func markAsRead(roomIDs: Set<String>) async {
        for roomID in roomIDs {
            guard let room = await BillieAccount.shared.room(roomID) else { continue }
            let info = room.infoPublisher.value
            guard info.unreadMessagesCount > 0 || info.unreadNotificationsCount > 0 || info.isMarkedUnread else { continue }
            if info.isMarkedUnread { _ = await room.flagAsUnread(false) }
            _ = await room.markAsRead(receiptType: .read)
            Task { await BillieReadRepair.ensureRead(room, isPrivate: false) }
        }
    }
    
    static func copyLink(spaceID: String) {
        UIPasteboard.general.string = "https://matrix.to/#/\(spaceID)"
    }
    
    static func setHidden(_ isHidden: Bool, spaceID: String) {
        Task { await BillieHiddenSpaces.shared.setHidden(isHidden, spaceID: spaceID) }
    }
    
    /// The menu's items, shared by the rail's right-click menu and the space lobby's ⋯ button.
    @ViewBuilder
    static func menuItems(spaceID: String, roomIDs: Set<String>, isHidden: Bool?, includesLeave: Bool, onLeave: (() -> Void)? = nil) -> some View {
        if !roomIDs.isEmpty {
            Button { Task { await markAsRead(roomIDs: roomIDs) } } label: { Label("Mark as Read", systemImage: "checkmark.circle") }
        }
        if let isHidden {
            Button { setHidden(!isHidden, spaceID: spaceID) } label: {
                Label(isHidden ? "Show in Sidebar" : "Hide from Sidebar", systemImage: isHidden ? "eye" : "eye.slash")
            }
        }
        Divider()
        Button { BillieSpaceSettings.open(spaceID: spaceID, request: .invite) } label: { Label("Invite", systemImage: "person.badge.plus") }
        Button { copyLink(spaceID: spaceID) } label: { Label("Copy Link", systemImage: "link") }
        Button { BillieSpaceSettings.open(spaceID: spaceID) } label: { Label("Space Settings", systemImage: "gearshape") }
        if includesLeave, let onLeave {
            Divider()
            Button(role: .destructive, action: onLeave) { Label("Leave Space", systemImage: "rectangle.portrait.and.arrow.right") }
        }
    }
}
