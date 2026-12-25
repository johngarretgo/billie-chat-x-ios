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
    /// Top-level spaces and their sub-spaces.
    var allFilters: [SpaceServiceFilter] = []
    var selectedSpaceID: String?
    /// The open chat, for the next/previous unread shortcuts.
    var selectedRoomID: String?
    var userProfile: UserProfile?
    var mediaProvider: MediaProviderProtocol?
    var presence = BilliePresence.online
    /// Off when the user turned off sharing their presence: others then always see them as offline.
    var sharesPresence = true

    var selectSpace: ((SpaceServiceFilter?) -> Void)?
    var openRoom: ((String) -> Void)?
    var newRoom: (() -> Void)?
    var showSettings: (() -> Void)?
    var setPresence: ((BilliePresence) -> Void)?

    /// Every space seen in the rail's spaces and their sub-spaces (set by the chat list).
    static var knownSpaceIDs = Set<String>()
    
    var visibleSpaces: [SpaceServiceFilter] {
        spaces.filter { !BillieHiddenSpaces.shared.ids.contains($0.room.id) }
    }
    
    var hiddenSpaces: [SpaceServiceFilter] {
        spaces.filter { BillieHiddenSpaces.shared.ids.contains($0.room.id) }
    }
    
    /// Whether the rail also shows the hidden spaces (dimmed), after the toggle under the spaces.
    var showsHiddenSpaces = false
    
    // MARK: - Last chat per space (as in Billie Chat)
    
    private static let lastRoomsKey = "billie.mac.lastRoomByScope"
    @ObservationIgnored private var lastRoomByScope = UserDefaults.standard.dictionary(forKey: lastRoomsKey) as? [String: String] ?? [:]
    
    private var scopeKey: String { selectedSpaceID ?? "all" }
    
    /// Remembers the chat opened in the current space (or All Chats).
    func rememberSelectedRoom(_ roomID: String?) {
        selectedRoomID = roomID
        // Space settings open like a chat; don't reopen them on the next visit to the space.
        guard let roomID, !Self.knownSpaceIDs.contains(roomID) else { return }
        lastRoomByScope[scopeKey] = roomID
        UserDefaults.standard.set(lastRoomByScope, forKey: Self.lastRoomsKey)
    }
    
    /// After a space switch, reopens the chat last open there, or its lobby.
    func restoreRoomForCurrentScope() {
        // A space saved here by older builds (its settings opened like a chat) showed Element X's space page; use the lobby.
        if let roomID = lastRoomByScope[scopeKey], !Self.knownSpaceIDs.contains(roomID) {
            if roomID != selectedRoomID { openRoom?(roomID) }
        } else {
            NotificationCenter.default.post(name: BillieLobbyAction.goToLobby, object: "chats")
        }
    }
}

struct BillieMacRailView: View {
    @State private var rail = BillieMacRail.shared
    @State private var isShowingNewMenu = false
    @State private var isShowingProfileMenu = false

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
                    if !rail.hiddenSpaces.isEmpty {
                        hiddenSpacesToggle
                        if rail.showsHiddenSpaces {
                            ForEach(rail.hiddenSpaces) { space in
                                spaceButton(space, isHidden: true)
                            }
                        }
                    }
                    newMenu
                }
                .padding(.vertical, 10)
            }
            VStack(spacing: 10) {
                iconButton(\.notifications, label: "Inbox", isSelected: false) { BillieTabSwitcher.showInbox() }
                // The profile picture opens the status and Settings menu (user's request: no separate Settings button).
                if let profile = rail.userProfile {
                    profileButton(profile)
                } else {
                    iconButton(\.settings, label: L10n.commonSettings, isSelected: false) { rail.showSettings?() }
                }
            }
            .padding(.vertical, 12)
        }
        .frame(width: 74)
        .background(Color.compound.bgSubtleSecondary.ignoresSafeArea(edges: .bottom))
        .task { await BillieHiddenSpaces.shared.load() }
    }

    private var shownPresence: BilliePresence { rail.sharesPresence ? rail.presence : .offline }
    
    private func profileButton(_ profile: UserProfile) -> some View {
        Button { isShowingProfileMenu = true } label: {
            LoadableAvatarImage(url: profile.avatarURL,
                                name: profile.displayName,
                                contentID: profile.id,
                                avatarSize: .custom(52),
                                mediaProvider: rail.mediaProvider)
                .overlay(alignment: .bottomTrailing) {
                    BilliePresenceDot(presence: shownPresence, size: 13)
                        .padding(2.5)
                        .background(Circle().fill(Color.compound.bgSubtleSecondary))
                }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isShowingProfileMenu, arrowEdge: .trailing) {
            BillieProfileMenu(profile: profile, presence: shownPresence, canChangePresence: rail.sharesPresence) { presence in
                isShowingProfileMenu = false
                rail.setPresence?(presence)
            } onSettings: {
                isShowingProfileMenu = false
                // The settings window can't open while the menu is still closing.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { rail.showSettings?() }
            }
        }
        .accessibilityLabel("Status and settings, \(shownPresence.title)")
        .help(shownPresence.title)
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

    /// A small chevron after the spaces that shows or hides the hidden ones.
    private var hiddenSpacesToggle: some View {
        Button {
            withAnimation(.elementDefault) { rail.showsHiddenSpaces.toggle() }
        } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .rotationEffect(.degrees(rail.showsHiddenSpaces ? 180 : 0))
                .foregroundStyle(.compound.iconSecondary)
                .frame(width: 46, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(rail.showsHiddenSpaces ? "Hide hidden spaces" : "Show hidden spaces")
        .accessibilityLabel(rail.showsHiddenSpaces ? "Hide hidden spaces" : "Show \(rail.hiddenSpaces.count) hidden spaces")
    }
    
    private func spaceButton(_ space: SpaceServiceFilter, isHidden: Bool = false) -> some View {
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
                .opacity(isHidden ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .contextMenu {
            BillieSpaceActions.menuItems(spaceID: space.room.id, roomIDs: space.allRoomIDs(in: rail.allFilters), isHidden: isHidden, includesLeave: false)
        }
        .accessibilityLabel(space.room.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(space.room.name)
    }

    /// The + button: Start chat, Create room or Create space (user's request).
    private var newMenu: some View {
        Button { isShowingNewMenu = true } label: {
            CompoundIcon(\.plus, size: .custom(BillieMacLayout.toolbarIconSize), relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconPrimary)
                .frame(width: 50, height: 50)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.compound.borderInteractiveSecondary, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isShowingNewMenu, arrowEdge: .trailing) {
            BillieNewMenu { choice in
                isShowingNewMenu = false
                switch choice {
                case .startChat: rail.newRoom?()
                case .createRoom: BillieLobbyAction.post(BillieLobbyAction.createRoom)
                case .createSpace:
                    // Spaces are created from the Spaces tab's flow, so show that tab first.
                    BillieTabSwitcher.select(.spaces)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { BillieLobbyAction.post(BillieLobbyAction.createSpace) }
                }
            }
        }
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

/// Billie Chat X for Mac: the + button's choices, each with an icon and a line saying what it does.
struct BillieNewMenu: View {
    enum Choice { case startChat, createRoom, createSpace }
    
    let onSelect: (Choice) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            row(.startChat, icon: \.chatNew, tint: .compound.iconAccentPrimary, title: L10n.actionStartChat, detail: "Message someone directly")
            row(.createRoom, icon: \.room, tint: Color(red: 0.2, green: 0.5, blue: 0.95), title: "Create room", detail: "A group chat on a topic")
            row(.createSpace, icon: \.space, tint: Color(red: 0.55, green: 0.35, blue: 0.9), title: "Create space", detail: "Group rooms for a team")
        }
        .padding(8)
        .frame(width: 280)
        .presentationCompactAdaptation(.popover)
    }
    
    private func row(_ choice: Choice, icon: KeyPath<CompoundIcons, Image>, tint: Color, title: String, detail: String) -> some View {
        Button { onSelect(choice) } label: {
            HStack(spacing: 12) {
                CompoundIcon(icon, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.12)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.compound.bodyMDSemibold)
                        .foregroundStyle(.compound.textPrimary)
                    Text(detail)
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(BillieHoverButtonStyle())
    }
}

/// Green when online, amber when busy, a grey ring when offline.
struct BilliePresenceDot: View {
    let presence: BilliePresence
    let size: CGFloat
    
    var body: some View {
        Group {
            switch presence {
            case .online: Circle().fill(Color(red: 0.13, green: 0.69, blue: 0.36))
            case .busy: Circle().fill(Color(red: 0.95, green: 0.62, blue: 0.07))
            case .offline: Circle().strokeBorder(Color.compound.iconSecondary, lineWidth: size * 0.24)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Billie Chat X for Mac: the profile picture's menu, to pick a status or open Settings.
struct BillieProfileMenu: View {
    let profile: UserProfile
    let presence: BilliePresence
    let canChangePresence: Bool
    let onPresence: (BilliePresence) -> Void
    let onSettings: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            VStack(alignment: .leading, spacing: 1) {
                Text(profile.displayName ?? profile.id)
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                Text(canChangePresence ? profile.id : "Your status is hidden from others. To pick one, turn on sharing your presence in Settings.")
                    .font(.compound.bodySM)
                    .foregroundStyle(.compound.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            Divider().padding(.vertical, 4)
            ForEach(BilliePresence.allCases, id: \.self) { option in
                row(title: option.title, isSelected: option == presence) { onPresence(option) } icon: {
                    BilliePresenceDot(presence: option, size: 12)
                }
                .disabled(!canChangePresence)
                .opacity(canChangePresence ? 1 : 0.45)
            }
            Divider().padding(.vertical, 4)
            row(title: L10n.commonSettings, isSelected: false, action: onSettings) {
                CompoundIcon(\.settings, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(.compound.iconSecondary)
            }
        }
        .padding(8)
        .frame(width: 250)
        .presentationCompactAdaptation(.popover)
    }
    
    private func row(title: String, isSelected: Bool, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon().frame(width: 22, height: 22)
                Text(title)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
                Spacer(minLength: 0)
                if isSelected {
                    CompoundIcon(\.check, size: .small, relativeTo: .compound.bodyLG)
                        .foregroundStyle(.compound.iconPrimary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(BillieHoverButtonStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
