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
        HStack(spacing: 0) {
            button(\.search, label: L10n.actionSearch, isSelected: current == .search) {
                if current != .search { BillieTabSwitcher.select(.search) }
            }
            button(\.notifications, label: "Inbox") { BillieTabSwitcher.showInbox() }
            if let onNew {
                button(\.plus, label: newLabel, action: onNew)
            }
        }
    }

    private func button(_ icon: KeyPath<CompoundIcons, Image>, label: String, isSelected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // The Mac draws the app at 77%, so its icons are larger to look like Billie Chat's.
            CompoundIcon(icon, size: BillieMacLayout.isMac ? .custom(BillieMacLayout.toolbarIconSize) : .medium, relativeTo: .compound.bodyLG)
                .foregroundStyle(isSelected ? Color.compound.iconAccentPrimary : .compound.iconPrimary)
                .frame(width: BillieMacLayout.isMac ? 42 : 34, height: BillieMacLayout.isMac ? 42 : 36)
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
        HStack(spacing: 10) {
            avatar
            titleView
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
                    CompoundIcon(\.space, size: .small, relativeTo: .compound.bodyLG)
                        .foregroundStyle(.compound.iconAccentPrimary)
                    titleText
                    CompoundIcon(\.settings, size: .xSmall, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconSecondary)
                }
                .padding(.leading, 12)
                .padding(.trailing, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.compound.bgSubtleSecondary))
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
                    titleText
                    CompoundIcon(\.chevronDown, size: .xSmall, relativeTo: .compound.bodyMD)
                        .foregroundStyle(.compound.iconSecondary)
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.compound.bgSubtleSecondary))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), switch between chats and spaces")
        } else {
            titleText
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
    private static var pendingSpaceID: String?
    
    static func open(spaceID: String) {
        pendingSpaceID = spaceID
        BillieRouter.open(.room(roomID: spaceID, via: []))
    }
    
    /// Whether the space flow that just started should open Settings; clears the request.
    static func takeRequest(for spaceID: String) -> Bool {
        guard pendingSpaceID == spaceID else { return false }
        pendingSpaceID = nil
        return true
    }
}
