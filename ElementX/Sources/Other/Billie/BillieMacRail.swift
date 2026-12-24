//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X for Mac: what the left rail shows and does, like Billie Chat for Mac's space sidebar.
/// The chat list fills it in and handles its buttons.
@Observable
final class BillieMacRail {
    static let shared = BillieMacRail()

    var unreadRooms: [HomeScreenRoom] = []
    /// Top-level spaces, before hiding.
    var spaces: [SpaceServiceFilter] = []
    var selectedSpaceID: String?
    /// The open chat, for the next/previous unread shortcuts.
    var selectedRoomID: String?
    var userProfile: UserProfile?
    var mediaProvider: MediaProviderProtocol?

    var selectSpace: ((SpaceServiceFilter?) -> Void)?
    var openRoom: ((String) -> Void)?
    var newRoom: (() -> Void)?
    var showSettings: (() -> Void)?

    var visibleSpaces: [SpaceServiceFilter] {
        spaces.filter { !BillieHiddenSpaces.shared.ids.contains($0.room.id) }
    }
    
    // MARK: - Last chat per space (as in Billie Chat)
    
    private static let lastRoomsKey = "billie.mac.lastRoomByScope"
    @ObservationIgnored private var lastRoomByScope = UserDefaults.standard.dictionary(forKey: lastRoomsKey) as? [String: String] ?? [:]
    
    private var scopeKey: String { selectedSpaceID ?? "all" }
    
    /// Remembers the chat opened in the current space (or All Chats).
    func rememberSelectedRoom(_ roomID: String?) {
        selectedRoomID = roomID
        guard let roomID else { return }
        lastRoomByScope[scopeKey] = roomID
        UserDefaults.standard.set(lastRoomByScope, forKey: Self.lastRoomsKey)
    }
    
    /// After a space switch, reopens the chat last open there, or its lobby.
    func restoreRoomForCurrentScope() {
        if let roomID = lastRoomByScope[scopeKey] {
            if roomID != selectedRoomID { openRoom?(roomID) }
        } else {
            NotificationCenter.default.post(name: BillieLobbyAction.goToLobby, object: "chats")
        }
    }
}

struct BillieMacRailView: View {
    @State private var rail = BillieMacRail.shared

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 10) {
                    homeButton
                    if !rail.unreadRooms.isEmpty {
                        ForEach(rail.unreadRooms.prefix(8)) { room in
                            unreadButton(room)
                        }
                        separator
                    } else {
                        separator
                    }
                    ForEach(rail.visibleSpaces) { space in
                        spaceButton(space)
                    }
                    newMenu
                }
                .padding(.vertical, 10)
            }
            VStack(spacing: 10) {
                // The profile picture opens Settings (user's request: no separate Settings button).
                if let profile = rail.userProfile {
                    Button { rail.showSettings?() } label: {
                        LoadableAvatarImage(url: profile.avatarURL,
                                            name: profile.displayName,
                                            contentID: profile.id,
                                            avatarSize: .custom(42),
                                            mediaProvider: rail.mediaProvider)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.commonSettings)
                    .help(L10n.commonSettings)
                } else {
                    iconButton(\.settings, label: L10n.commonSettings, isSelected: false) { rail.showSettings?() }
                }
            }
            .padding(.vertical, 12)
        }
        .frame(width: 74)
        .background(Color.compound.bgSubtleSecondary.ignoresSafeArea())
        .task { await BillieHiddenSpaces.shared.load() }
    }

    private var separator: some View {
        Capsule()
            .fill(Color.compound.borderInteractiveSecondary)
            .frame(width: 28, height: 1)
            .padding(.vertical, 2)
    }

    private var homeButton: some View {
        iconButton(\.home, label: "Home", isSelected: rail.selectedSpaceID == nil) {
            BillieTabSwitcher.select(.chats)
            rail.selectSpace?(nil)
        }
    }

    private func unreadButton(_ room: HomeScreenRoom) -> some View {
        Button {
            if let roomID = room.roomID { rail.openRoom?(roomID) }
        } label: {
            RoomAvatarImage(avatar: room.avatar, avatarSize: .custom(46), mediaProvider: rail.mediaProvider)
                .overlay(alignment: .topTrailing) {
                    Circle()
                        .fill(room.badges.isMentionShown ? Color.compound.iconCriticalPrimary : Color.compound.iconAccentPrimary)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color.compound.bgSubtleSecondary, lineWidth: 2))
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(room.name)
        .help(room.name)
    }

    private func spaceButton(_ space: SpaceServiceFilter) -> some View {
        let isSelected = rail.selectedSpaceID == space.room.id
        return Button {
            BillieTabSwitcher.select(.chats)
            rail.selectSpace?(space)
        } label: {
            RoomAvatarImage(avatar: .space(id: space.room.id, name: space.room.name, avatarURL: space.room.avatarURL),
                            avatarSize: .custom(46),
                            mediaProvider: rail.mediaProvider)
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? Color.compound.iconPrimary : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(space.room.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(space.room.name)
    }

    /// The + button: Start chat, Create room or Create space (user's request).
    private var newMenu: some View {
        Menu {
            Button { rail.newRoom?() } label: { Label(L10n.actionStartChat, icon: \.chatNew) }
            Button { BillieLobbyAction.post(BillieLobbyAction.createRoom) } label: { Label("Create room", icon: \.room) }
            Button {
                // Spaces are created from the Spaces tab's flow, so show that tab first.
                BillieTabSwitcher.select(.spaces)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { BillieLobbyAction.post(BillieLobbyAction.createSpace) }
            } label: { Label("Create space", icon: \.space) }
        } label: {
            CompoundIcon(\.plus, size: .custom(BillieMacLayout.toolbarIconSize), relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconPrimary)
                .frame(width: 50, height: 50)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.compound.borderInteractiveSecondary, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("New")
        .help("Start chat, create room or create space")
    }
    
    private func iconButton(_ icon: KeyPath<CompoundIcons, Image>, label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompoundIcon(icon, size: .custom(BillieMacLayout.toolbarIconSize), relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconPrimary)
                .frame(width: 50, height: 50)
                .background(RoundedRectangle(cornerRadius: 12)
                    .fill(isSelected ? Color.compound.bgCanvasDefault : Color.clear)
                    .shadow(color: .black.opacity(isSelected ? 0.08 : 0), radius: 2, y: 1))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.compound.borderInteractiveSecondary, lineWidth: isSelected ? 0 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(label)
    }
}
