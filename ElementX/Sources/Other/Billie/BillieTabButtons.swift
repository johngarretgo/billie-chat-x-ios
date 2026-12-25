//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X has no tab bar or rail: each screen's header carries these buttons instead.
enum BillieTab: Hashable { case chats, spaces, search }

enum BillieTabSwitcher {
    static let selectTab = Notification.Name("billieSelectTab")
    static let openInbox = Notification.Name("billieOpenInbox")

    static func select(_ tab: BillieTab) {
        NotificationCenter.default.post(name: selectTab, object: nil, userInfo: ["tab": tab])
    }

    static func tab(from notification: Notification) -> BillieTab? {
        notification.userInfo?["tab"] as? BillieTab
    }

    /// Shows the chats and opens the Inbox there (it lists the chat list's invites).
    /// Opens the inbox, on the given tab's name (Mentions, Invites or Bookmarks) if any.
    static func showInbox(tab: String? = nil) {
        select(.chats)
        NotificationCenter.default.post(name: openInbox, object: nil, userInfo: tab.map { ["tab": $0] })
    }
}

/// Search, inbox and new, in one group: the header's right side.
struct BillieTabButtons: View {
    let current: BillieTab
    var newLabel = L10n.actionStartChat
    var onNew: (() -> Void)?

    var body: some View {
        HStack(spacing: BillieMacLayout.isMac ? 8 : 0) {
            button(\.search, label: L10n.actionSearch, isSelected: current == .search) {
                if current != .search { BillieTabSwitcher.select(.search) }
            }
            // Billie Chat X for Mac: the inbox is in the left rail, above the profile picture (user's request).
            if !BillieMacLayout.isMac {
                button(\.notifications, label: "Inbox") { BillieTabSwitcher.showInbox() }
            }
            if let onNew {
                button(\.plus, label: newLabel, action: onNew)
            }
        }
    }

    private func button(_ icon: KeyPath<CompoundIcons, Image>, label: String, isSelected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // The Mac draws the app at 77%, so its icons are larger to look like Billie Chat's.
            CompoundIcon(icon, size: BillieMacLayout.isMac ? .custom(22) : .medium, relativeTo: .compound.bodyLG)
                .foregroundStyle(isSelected ? Color.compound.iconAccentPrimary : .compound.iconPrimary)
                .frame(width: BillieMacLayout.isMac ? 38 : 34, height: BillieMacLayout.isMac ? 34 : 36)
                // Billie Chat X for Mac: a rounded outline like the filter pills (user's request).
                .overlay {
                    if BillieMacLayout.isMac {
                        RoundedRectangle(cornerRadius: 10)
                            .inset(by: 0.5)
                            .stroke(Color.compound.borderInteractiveSecondary)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A screen's header row: avatar and title on the left, the tab buttons on the right.
/// With a tab, the title is a menu that switches between Chats and Spaces.
struct BillieScreenHeader<Avatar: View, Buttons: View>: View {
    let title: String
    var tab: BillieTab?
    /// Billie Chat X for Mac: inside a space, the title opens that space's settings (user's request).
    var spaceSettingsID: String?
    let avatar: Avatar
    let buttons: Buttons

    var body: some View {
        HStack(spacing: BillieMacLayout.isMac ? 8 : 10) {
            avatar
            titleView
            // Billie Chat X for Mac: a small Lobby pill after the Chats pill (and a space's name); the Spaces list
            // always shows its lobby, so it has none.
            if ProcessInfo.processInfo.isRunningOnMac, tab == .chats {
                BillieLobbyPill()
            }
            Spacer(minLength: 8)
            buttons
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var titleView: some View {
        if let spaceSettingsID {
            Button { BillieSpaceSettings.open(spaceID: spaceSettingsID) } label: {
                HStack(spacing: 6) {
                    spaceAvatar(spaceSettingsID)
                    // Billie Chat X for Mac: the same font and size as the Chats pill (user's request).
                    Text(title)
                        .font(.compound.bodyMD)
                        .foregroundStyle(.compound.textPrimary)
                        .lineLimit(1)
                }
                .padding(.leading, 8)
                .padding(.trailing, 12)
                .padding(.vertical, ProcessInfo.processInfo.isRunningOnMac ? 7 : 5)
                .background(Capsule().fill(Color.compound.bgSubtleSecondary))
                .billiePillOutline()
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Space settings")
            .accessibilityLabel("\(title) space settings")
        } else if let tab, tab != .search {
            Menu {
                Picker(selection: Binding { tab } set: { if $0 != tab { BillieTabSwitcher.select($0) } }) {
                    Label(L10n.screenHomeTabChats, icon: \.chat).tag(BillieTab.chats)
                    Label(L10n.screenHomeTabSpaces, icon: \.space).tag(BillieTab.spaces)
                } label: {
                    EmptyView()
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    // Billie Chat X for Mac: an icon before the title (user's request).
                    if ProcessInfo.processInfo.isRunningOnMac {
                        CompoundIcon(tab == .spaces ? \.space : \.chat, size: .small, relativeTo: .compound.bodyLG)
                            .foregroundStyle(.compound.iconAccentPrimary)
                            .padding(.trailing, 2)
                    }
                    if ProcessInfo.processInfo.isRunningOnMac {
                        Text(title)
                            .font(.compound.bodyMD)
                            .foregroundStyle(.compound.textPrimary)
                    } else {
                        titleText
                    }
                    CompoundIcon(\.chevronDown, size: .xSmall, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconSecondary)
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, ProcessInfo.processInfo.isRunningOnMac ? 7 : 5)
                .background(Capsule().fill(Color.compound.bgSubtleSecondary))
                .billiePillOutline()
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), switch between chats and spaces")
        } else {
            titleText
        }
    }

    /// The space's own picture (user's request), or the space icon until the space is known.
    @ViewBuilder
    private func spaceAvatar(_ spaceID: String) -> some View {
        if let space = BillieMacRail.shared.allFilters.first(where: { $0.room.id == spaceID }) {
            RoomAvatarImage(avatar: .space(id: spaceID, name: space.room.name, avatarURL: space.room.avatarURL),
                            avatarSize: .custom(22),
                            mediaProvider: BillieMacRail.shared.mediaProvider)
        } else {
            CompoundIcon(\.space, size: .small, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconAccentPrimary)
        }
    }

    private var titleText: some View {
        Text(title)
            .font(.compound.bodyLGSemibold)
            .foregroundStyle(.compound.textPrimary)
            .lineLimit(1)
            .fixedSize()
    }
}

/// Billie Chat X for Mac: opens a space's settings from the chat list header. The space opens in the detail
/// pane and its flow then goes straight to Settings.
enum BillieSpaceSettings {
    /// What to show once the space is open.
    enum Request { case settings, members, invite }
    
    private static var pending: (spaceID: String, request: Request, roomProxy: JoinedRoomProxyProtocol?)?
    
    /// Posted on the Mac with the space's ID; the Chats flow loads the space, then shows the page.
    static let openPage = Notification.Name("billieSpaceSettingsOpenPage")
    
    static func open(spaceID: String, request: Request = .settings) {
        pending = (spaceID, request, nil)
        if ProcessInfo.processInfo.isRunningOnMac {
            BillieTabSwitcher.select(.chats)
            NotificationCenter.default.post(name: openPage, object: nil, userInfo: ["spaceID": spaceID])
        } else {
            BillieRouter.open(.room(roomID: spaceID, via: []))
        }
    }
    
    /// Hands over the loaded space, so its page can show at once. False when something else was asked for meanwhile.
    static func setLoaded(_ roomProxy: JoinedRoomProxyProtocol) -> Bool {
        guard pending?.spaceID == roomProxy.id else { return false }
        pending?.roomProxy = roomProxy
        return true
    }
    
    /// What the space flow that just started should show, if anything; clears the request.
    static func takeRequest(for spaceID: String) -> (request: Request, roomProxy: JoinedRoomProxyProtocol?)? {
        guard let pending, pending.spaceID == spaceID else { return nil }
        self.pending = nil
        return (pending.request, pending.roomProxy)
    }
}

/// Billie Chat X: opens a room's details and then its invite screen (the space lobby's Invite).
enum BillieRoomInvite {
    private static var pendingRoomID: String?
    
    static func open(roomID: String) {
        pendingRoomID = roomID
        BillieRouter.open(.roomDetails(roomID: roomID))
    }
    
    /// Whether an invite was asked for this room; clears the request.
    static func takeRequest(for roomID: String) -> Bool {
        guard pendingRoomID == roomID else { return false }
        pendingRoomID = nil
        return true
    }
}

/// Billie Chat X for Mac: shows the lobby beside the chat list (closes the open chat or space).
struct BillieLobbyPill: View {
    var body: some View {
        Button {
            NotificationCenter.default.post(name: BillieLobbyAction.goToLobby, object: "chats")
        } label: {
            HStack(spacing: 4) {
                CompoundIcon(\.home, size: .xSmall, relativeTo: .compound.bodyMD)
                    .foregroundStyle(.compound.iconAccentPrimary)
                Text("Lobby")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Color.compound.bgSubtleSecondary))
            .billiePillOutline()
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Go to Lobby")
    }
}

private extension View {
    /// The filter pills' thin outline, on the Mac header pills.
    @ViewBuilder
    func billiePillOutline() -> some View {
        if ProcessInfo.processInfo.isRunningOnMac {
            overlay(Capsule().inset(by: 0.5).stroke(Color.compound.borderInteractiveSecondary))
        } else {
            self
        }
    }
}
