//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X for Mac: the chat header's buttons, like Billie Chat for Mac: search this chat, call (1:1 chats),
/// threads, media, a few members with the count, and chat details.
struct BillieMacRoomHeaderButtons: View {
    // Observed: the member avatars arrive after the chat opens.
    @ObservedObject var context: RoomScreenViewModel.Context

    var body: some View {
        HStack(spacing: 2) {
            button(\.search, label: "Search this chat") { context.send(viewAction: .searchInRoom) }
            if context.viewState.shouldShowCallButton {
                button(\.voiceCall, label: "Call") { context.send(viewAction: .displayCall(isVoiceCall: true)) }
            }
            if context.viewState.roomThreadListEnabled {
                button(\.threads, label: "Threads") { context.send(viewAction: .displayThreadList) }
            }
            button(\.image, label: "Media and files") { context.send(viewAction: .displayMediaEventsTimeline) }
            if !context.viewState.isDM, context.viewState.billieJoinedMembersCount > 0 {
                members
            }
            button(\.overflowHorizontal, label: "Chat details") { context.send(viewAction: .displayRoomDetails) }
        }
    }

    // Not a Button: in the Mac toolbar a button becomes a native bar item that keeps only its text,
    // so the avatars never drew.
    private var members: some View {
        HStack(spacing: 6) {
                HStack(spacing: -8) {
                    ForEach(context.viewState.billieMemberAvatars, id: \.id) { member in
                        LoadableAvatarImage(url: member.avatarURL,
                                            name: member.displayName,
                                            contentID: member.id,
                                            avatarSize: .custom(32),
                                            mediaProvider: context.mediaProvider)
                            .overlay(Circle().stroke(Color.compound.bgCanvasDefault, lineWidth: 2))
                    }
                }
                Text("\(context.viewState.billieJoinedMembersCount)")
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textPrimary)
            }
            .padding(.horizontal, 6)
            .frame(height: 36)
            .contentShape(Rectangle())
            .onTapGesture { context.send(viewAction: .displayRoomMembers) }
            .help("Members")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(context.viewState.billieJoinedMembersCount) members")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { context.send(viewAction: .displayRoomMembers) }
    }

    private func button(_ icon: KeyPath<CompoundIcons, Image>, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompoundIcon(icon, size: .custom(BillieMacLayout.toolbarIconSize), relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconPrimary)
                .frame(width: 42, height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(label)
        .help(label)
    }
}
