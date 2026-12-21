//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Invites marked read (`com.bechat.read_invites`) or dismissed (`moe.sable.dismissed_invites`), shared with Billie Chat.
@Observable
final class BillieInvites {
    static let shared = BillieInvites()
    static let readType = "com.bechat.read_invites"
    static let dismissedType = "moe.sable.dismissed_invites"

    private(set) var readIDs = Set<String>()
    private(set) var dismissedIDs = Set<String>()

    func load() async {
        readIDs = Set(await ids(Self.readType))
        dismissedIDs = Set(await ids(Self.dismissedType))
    }

    func markRead(_ roomID: String, pending: [String]) async {
        readIDs.insert(roomID)
        await save(Self.readType, add: roomID, pending: pending)
    }

    func dismiss(_ roomID: String, pending: [String]) async {
        dismissedIDs.insert(roomID)
        await save(Self.dismissedType, add: roomID, pending: pending)
    }

    private func ids(_ type: String) async -> [String] {
        (await BillieAccount.shared.accountDataObject(type))?["roomIds"] as? [String] ?? []
    }

    /// Like Billie Chat, invites that are no longer pending are dropped so the list doesn't grow forever.
    private func save(_ type: String, add roomID: String, pending: [String]) async {
        let pendingSet = Set(pending)
        let next = (await ids(type)).filter { $0 != roomID && pendingSet.contains($0) } + [roomID]
        await BillieAccount.shared.setAccountData(type, object: ["roomIds": next])
    }
}

/// Recently opened chats, newest first, for the greeting header (kept on this device).
enum BillieRecentChats {
    private static let key = "billie.recentChats"

    static var ids: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func record(_ roomID: String) {
        UserDefaults.standard.set(Array(([roomID] + ids.filter { $0 != roomID }).prefix(12)), forKey: key)
    }
}

/// Billie Chat's top of All Chats: a greeting, then unread chats and invites as round avatars (invites carry a mail badge).
struct BillieHomeHeader: View {
    let rooms: [HomeScreenRoom]
    let mediaProvider: MediaProviderProtocol?
    let onSelect: (String) -> Void
    @State private var invites = BillieInvites.shared
    @AppStorage("billie.homeHeaderHidden") private var isHidden = false
    @AppStorage("billie.favouritesSectionHidden") private var isFavouritesSectionHidden = false

    private var pendingInviteIDs: [String] {
        rooms.filter { $0.inviter != nil }.compactMap(\.roomID)
    }

    private var trayRooms: [HomeScreenRoom] {
        rooms.filter { room in
            guard let roomID = room.roomID else { return false }
            if room.inviter != nil {
                return !invites.dismissedIDs.contains(roomID)
            }
            return room.badges.isDotShown && !room.badges.isMuteShown
        }
        .prefix(20)
        .map(\.self)
    }

    private var recentRooms: [HomeScreenRoom] {
        let byID = Dictionary(rooms.compactMap { room in room.roomID.map { ($0, room) } }) { first, _ in first }
        return BillieRecentChats.ids.compactMap { byID[$0] }.filter { $0.inviter == nil }.prefix(10).map(\.self)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(Self.greeting())
                    .font(.compound.headingSMSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .contextMenu {
                        if isFavouritesSectionHidden {
                            Button {
                                isFavouritesSectionHidden = false
                            } label: {
                                Label("Show Favorites section", icon: \.favourite)
                            }
                        }
                    }
                Spacer()
                Button {
                    withAnimation(.elementDefault) { isHidden.toggle() }
                } label: {
                    CompoundIcon(\.chevronDown, size: .small, relativeTo: .compound.bodyMD)
                        .rotationEffect(.degrees(isHidden ? -90 : 0))
                        .foregroundStyle(.compound.iconSecondary)
                }
                .accessibilityLabel(isHidden ? "Show" : "Hide")
            }

            if !isHidden {
                if !trayRooms.isEmpty {
                    row(title: "Unread", rooms: trayRooms)
                }
                if !recentRooms.isEmpty {
                    row(title: "Recents", rooms: recentRooms)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .task { await invites.load() }
    }

    private func row(title: String, rooms: [HomeScreenRoom]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.compound.bodyXSSemibold)
                .foregroundStyle(.compound.textSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(rooms) { room in
                        avatar(room)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func avatar(_ room: HomeScreenRoom) -> some View {
        Button {
            if let roomID = room.roomID { onSelect(roomID) }
        } label: {
            VStack(spacing: 4) {
                RoomAvatarImage(avatar: room.avatar, avatarSize: .room(on: .chats), mediaProvider: mediaProvider)
                    .overlay(alignment: .topTrailing) { badge(room) }
                Text(room.name)
                    .font(.compound.bodyXS)
                    .foregroundStyle(.compound.textSecondary)
                    .lineLimit(1)
                    .frame(width: 56)
            }
        }
        .buttonStyle(.plain)
        .contextMenu {
            if room.inviter != nil, let roomID = room.roomID {
                Button {
                    Task { await invites.markRead(roomID, pending: pendingInviteIDs) }
                } label: { Label("Mark invite read", icon: \.markAsRead) }
                Button(role: .destructive) {
                    Task { await invites.dismiss(roomID, pending: pendingInviteIDs) }
                } label: { Label("Dismiss", icon: \.close) }
            }
        }
        .accessibilityLabel(room.name)
    }

    @ViewBuilder
    private func badge(_ room: HomeScreenRoom) -> some View {
        if room.inviter != nil {
            let isRead = room.roomID.map { invites.readIDs.contains($0) } ?? false
            CompoundIcon(\.email, size: .xSmall, relativeTo: .compound.bodyXS)
                .foregroundStyle(.white)
                .padding(3)
                .background(Circle().fill(isRead ? Color.compound.iconSecondary : Color.compound.iconAccentPrimary))
                .offset(x: 4, y: -4)
        } else if room.badges.isMentionShown {
            Text("@")
                .font(.compound.bodyXSSemibold)
                .foregroundStyle(.white)
                .frame(width: 16, height: 16)
                .background(Circle().fill(Color.compound.iconAccentPrimary))
                .offset(x: 4, y: -4)
        } else if room.badges.isDotShown {
            Circle()
                .fill(Color.compound.iconAccentPrimary)
                .frame(width: 12, height: 12)
                .overlay(Circle().stroke(Color.compound.bgCanvasDefault, lineWidth: 2))
                .offset(x: 2, y: -2)
        }
    }

    static func greeting(at date: Date = .now) -> String {
        switch Calendar.current.component(.hour, from: date) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}
