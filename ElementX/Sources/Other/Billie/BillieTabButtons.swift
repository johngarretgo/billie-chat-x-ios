//
// Copyright 2026 BillEase.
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
    static func showInbox() {
        select(.chats)
        NotificationCenter.default.post(name: openInbox, object: nil)
    }
}

/// Search, inbox, the Chats/Spaces toggle and new, in one group: the header's right side.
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
            // One toggle between Chats and Spaces: it shows where it goes.
            if current == .chats {
                button(\.space, label: L10n.screenHomeTabSpaces) { BillieTabSwitcher.select(.spaces) }
            } else {
                button(\.chat, label: L10n.screenHomeTabChats) { BillieTabSwitcher.select(.chats) }
            }
            if let onNew {
                button(\.plus, label: newLabel, action: onNew)
            }
        }
    }

    private func button(_ icon: KeyPath<CompoundIcons, Image>, label: String, isSelected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompoundIcon(icon, size: .medium, relativeTo: .compound.bodyLG)
                .foregroundStyle(isSelected ? Color.compound.iconAccentPrimary : .compound.iconPrimary)
                .frame(width: 34, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A screen's header row: avatar and title on the left, the tab buttons on the right.
struct BillieScreenHeader<Avatar: View, Buttons: View>: View {
    let title: String
    let avatar: Avatar
    let buttons: Buttons

    var body: some View {
        HStack(spacing: 10) {
            avatar
            Text(title)
                .font(.compound.headingSMSemibold)
                .foregroundStyle(.compound.textPrimary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 8)
            buttons
        }
        .frame(maxWidth: .infinity)
    }
}
