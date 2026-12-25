//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import MatrixRustSDK
import SwiftUI

/// Billie Chat's Inbox: Mentions (messages that mention you), Invites and Bookmarks.
struct BillieInboxScreen: View {
    enum Tab: String, CaseIterable, Identifiable {
        case mentions = "Mentions"
        case invites = "Invites"
        case bookmarks = "Bookmarks"
        var id: String { rawValue }
    }

    let invites: [HomeScreenRoom]
    let mediaProvider: MediaProviderProtocol?
    let onSelectRoom: (String) -> Void

    @State private var tab: Tab
    @State private var mentions = BillieMentions()
    @Environment(\.dismiss) private var dismiss

    init(invites: [HomeScreenRoom], mediaProvider: MediaProviderProtocol?, initialTab: Tab = .mentions, onSelectRoom: @escaping (String) -> Void) {
        self.invites = invites
        self.mediaProvider = mediaProvider
        self.onSelectRoom = onSelectRoom
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Inbox", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                switch tab {
                case .mentions: mentionsList
                case .invites: invitesList
                case .bookmarks: BookmarksScreen(isEmbedded: true)
                }
            }
            .navigationTitle("Inbox")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.actionDone) { dismiss() }
                }
            }
            .task { await mentions.load() }
        }
    }

    @ViewBuilder
    private var mentionsList: some View {
        if mentions.items.isEmpty {
            placeholder(isLoading: mentions.isLoading, icon: \.mention, title: "No mentions", text: "Messages that mention you show up here.")
        } else {
            List(mentions.items) { item in
                Button {
                    dismiss()
                    BillieRouter.open(.event(eventID: item.eventID, roomID: item.roomID, via: []))
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.roomName)
                                .font(.compound.bodySMSemibold)
                                .foregroundStyle(.compound.textSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text(item.date.formattedMinimal())
                                .font(.compound.bodyXS)
                                .foregroundStyle(.compound.textSecondary)
                        }
                        Text(item.senderName)
                            .font(.compound.bodyMDSemibold)
                            .foregroundStyle(.compound.textPrimary)
                        Text(item.body)
                            .font(.compound.bodyMD)
                            .foregroundStyle(.compound.textPrimary)
                            .lineLimit(3)
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
            .refreshable { await mentions.load() }
        }
    }

    @ViewBuilder
    private var invitesList: some View {
        if invites.isEmpty {
            placeholder(isLoading: false, icon: \.email, title: "No invites", text: "Chats you're invited to show up here.")
        } else {
            List(invites) { room in
                Button {
                    dismiss()
                    if let roomID = room.roomID { onSelectRoom(roomID) }
                } label: {
                    HStack(spacing: 12) {
                        RoomAvatarImage(avatar: room.avatar, avatarSize: .room(on: .chats), mediaProvider: mediaProvider)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(room.name).font(.compound.bodyLGSemibold).foregroundStyle(.compound.textPrimary)
                            if let inviter = room.inviter {
                                Text("Invited by \(inviter.displayName ?? inviter.id)")
                                    .font(.compound.bodySM)
                                    .foregroundStyle(.compound.textSecondary)
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
    }

    private func placeholder(isLoading: Bool, icon: KeyPath<CompoundIcons, Image>, title: String, text: String) -> some View {
        VStack(spacing: 12) {
            if isLoading {
                ProgressView()
            } else {
                CompoundIcon(icon, size: .medium, relativeTo: .compound.headingMD)
                    .foregroundStyle(.compound.iconSecondary)
                Text(title).font(.compound.headingSMSemibold)
                Text(text)
                    .font(.compound.bodyMD)
                    .foregroundStyle(.compound.textSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Messages that mention you, from the homeserver's notifications list (`only=highlight`), decrypted on the device.
@Observable
final class BillieMentions {
    struct Item: Identifiable, Hashable {
        let roomID: String
        let eventID: String
        let roomName: String
        let senderName: String
        let date: Date
        var body: String
        var isEncrypted = false
        var id: String { eventID }
    }

    private(set) var items: [Item] = []
    private(set) var isLoading = false

    func load() async {
        isLoading = true
        defer { isLoading = false }
        guard let result = await BillieAccount.shared.clientAPI("GET", "/_matrix/client/v3/notifications?only=highlight&limit=40"),
              result.status == 200,
              let notifications = result.json?["notifications"] as? [[String: Any]] else {
            return
        }

        var loaded: [Item] = []
        for notification in notifications {
            guard let roomID = notification["room_id"] as? String,
                  let event = notification["event"] as? [String: Any],
                  let eventID = event["event_id"] as? String else { continue }
            let timestamp = (notification["ts"] as? Double) ?? (event["origin_server_ts"] as? Double) ?? 0
            let sender = event["sender"] as? String ?? ""

            var body = ((event["content"] as? [String: Any])?["body"] as? String)
            var roomName = roomID
            var senderName = sender
            if let roomProxy = await BillieAccount.shared.room(roomID) {
                roomName = roomProxy.infoPublisher.value.displayName ?? roomID
                if body == nil, case let .success(decrypted) = await roomProxy.loadOrFetchEventDetails(for: eventID) {
                    body = Self.body(of: decrypted)
                }
                if case let .success(member) = await roomProxy.getMember(userID: sender) {
                    senderName = member.displayName ?? sender
                }
            }
            loaded.append(Item(roomID: roomID, eventID: eventID, roomName: roomName, senderName: senderName,
                               date: Date(timeIntervalSince1970: timestamp / 1000), body: body ?? "Decrypting…", isEncrypted: body == nil))
        }
        items = loaded
        for item in loaded where item.isEncrypted {
            Task {
                let body = await Self.decryptedBody(roomID: item.roomID, eventID: item.eventID)
                guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
                items[index].body = body ?? "Encrypted message"
                items[index].isEncrypted = false
            }
        }
    }
    
    /// A message's text, decrypted on this device. The first try fails when the message's key isn't here yet, which
    /// makes the SDK fetch it from the key backup, so keep trying for a while.
    static func decryptedBody(roomID: String, eventID: String) async -> String? {
        guard let roomProxy = await BillieAccount.shared.room(roomID) else { return nil }
        for delay in [0, 1, 2, 3, 5, 8] {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return nil }
            if case let .success(event) = await roomProxy.loadOrFetchEventDetails(for: eventID), let body = body(of: event) {
                return body
            }
        }
        return nil
    }

    /// The text shown for a decrypted message: its body, or the kind of attachment.
    static func body(of event: TimelineEvent) -> String? {
        guard case let .messageLike(content) = try? event.content(),
              case let .roomMessage(messageType, _) = content else { return nil }
        return switch messageType {
        case .text(let text): text.body
        case .emote(let emote): emote.body
        case .notice(let notice): notice.body
        case .image: "Image"
        case .file: "File"
        case .video: "Video"
        default: nil
        }
    }
}
