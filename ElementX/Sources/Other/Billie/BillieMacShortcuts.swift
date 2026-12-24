//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Billie Chat X for Mac: Billie Chat's keyboard shortcuts (its General and Navigation ones), plus ⌘, for Settings.
/// Hidden buttons at the window's root, so the shortcuts work wherever the focus is.
struct BillieMacShortcuts: View {
    @State private var rail = BillieMacRail.shared
    
    var body: some View {
        ZStack {
            shortcut("f", .command) { BillieQuickSearch.searchMessages(for: "") }
            shortcut("k", .command) { BillieTabSwitcher.select(.search) }
            shortcut("b", [.command, .shift]) { BillieTabSwitcher.showInbox(tab: "Bookmarks") }
            shortcut("n", [.command, .shift]) {
                BillieTabSwitcher.select(.chats)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { BillieLobbyAction.post(BillieLobbyAction.createRoom) }
            }
            shortcut("n", .option) { open(unreadRooms.first) }
            shortcut(.downArrow, [.option, .shift]) { cycleUnread(by: 1) }
            shortcut(.upArrow, [.option, .shift]) { cycleUnread(by: -1) }
            shortcut(",", .command) { rail.showSettings?() }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }
    
    /// Unread chats, those that mention you first ("highest priority" in Billie Chat).
    private var unreadRooms: [HomeScreenRoom] {
        rail.unreadRooms.filter(\.badges.isMentionShown) + rail.unreadRooms.filter { !$0.badges.isMentionShown }
    }
    
    private func cycleUnread(by step: Int) {
        let rooms = unreadRooms
        guard !rooms.isEmpty else { return }
        let index = rooms.firstIndex { $0.roomID == rail.selectedRoomID }
        let next = index.map { ($0 + step + rooms.count) % rooms.count } ?? (step > 0 ? 0 : rooms.count - 1)
        open(rooms[next])
    }
    
    private func open(_ room: HomeScreenRoom?) {
        guard let roomID = room?.roomID else { return }
        rail.openRoom?(roomID)
    }
    
    private func shortcut(_ key: KeyEquivalent, _ modifiers: EventModifiers, action: @escaping () -> Void) -> some View {
        Button("", action: action)
            .keyboardShortcut(key, modifiers: modifiers)
    }
}
