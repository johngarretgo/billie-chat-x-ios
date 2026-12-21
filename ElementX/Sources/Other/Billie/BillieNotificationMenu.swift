//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// A chat's notification choices, the same four as Billie Chat: match the default, all messages,
/// mentions and keywords, or mute. Only the last three add a rule for the chat.
enum BillieNotificationChoice: CaseIterable, Identifiable {
    case matchDefault
    case allMessages
    case mentionsAndKeywords
    case mute

    var id: Self { self }

    init(mode: RoomNotificationModeProxy?) {
        switch mode {
        case nil: self = .matchDefault
        case .allMessages: self = .allMessages
        case .mentionsAndKeywordsOnly: self = .mentionsAndKeywords
        case .mute: self = .mute
        }
    }

    /// The room mode to set; nil restores the default.
    var mode: RoomNotificationModeProxy? {
        switch self {
        case .matchDefault: nil
        case .allMessages: .allMessages
        case .mentionsAndKeywords: .mentionsAndKeywordsOnly
        case .mute: .mute
        }
    }

    var title: String {
        switch self {
        case .matchDefault: "Match default settings"
        case .allMessages: L10n.screenRoomNotificationSettingsModeAllMessages
        case .mentionsAndKeywords: L10n.screenRoomNotificationSettingsModeMentionsAndKeywords
        case .mute: "Mute chat"
        }
    }
}

/// The Notifications submenu in a chat's long-press menu.
struct BillieNotificationMenu: View {
    let mode: RoomNotificationModeProxy?
    let onSelect: (RoomNotificationModeProxy?) -> Void

    var body: some View {
        Menu {
            ForEach(BillieNotificationChoice.allCases) { choice in
                Button {
                    if choice != BillieNotificationChoice(mode: mode) {
                        onSelect(choice.mode)
                    }
                } label: {
                    if choice == BillieNotificationChoice(mode: mode) {
                        Label(choice.title, systemImage: "checkmark")
                    } else {
                        Text(choice.title)
                    }
                }
            }
        } label: {
            Label("Notifications", icon: mode == .mute ? \.notificationsOff : \.notifications)
        }
    }
}
