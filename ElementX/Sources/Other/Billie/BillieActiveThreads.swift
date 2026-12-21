//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Threads with a reply in the last 2 days, shown nested under their chat in the chat list (as in Billie Chat).
@Observable
final class BillieActiveThreads {
    struct Thread: Identifiable, Hashable {
        let id: String
        let title: String
        let latest: Date
        let replies: UInt
    }

    static let shared = BillieActiveThreads()
    private static let window: TimeInterval = 2 * 24 * 60 * 60
    private static let refreshInterval: TimeInterval = 120

    private(set) var threads: [String: [Thread]] = [:]
    private var loadedAt: [String: Date] = [:]
    private var services: [String: RoomThreadListServiceProxyProtocol] = [:]

    /// Refreshes the threads of chats with a message in the last 2 days (at most every 2 minutes per chat).
    func refresh(rooms: [(id: String, lastMessageDate: Date?)]) async {
        let cutoff = Date.now.addingTimeInterval(-Self.window)
        let recent = rooms.filter { ($0.lastMessageDate ?? .distantPast) > cutoff }.prefix(20)

        for room in recent {
            if let last = loadedAt[room.id], Date.now.timeIntervalSince(last) < Self.refreshInterval { continue }
            loadedAt[room.id] = .now

            let service: RoomThreadListServiceProxyProtocol
            if let existing = services[room.id] {
                service = existing
            } else {
                guard let roomProxy = await BillieAccount.shared.room(room.id) else { continue }
                service = roomProxy.threadListService()
                services[room.id] = service
            }
            if service.itemsPublisher.value.isEmpty {
                _ = await service.paginate()
            }
            await BillieThreadNames.shared.load(roomID: room.id)
            threads[room.id] = Self.active(service.itemsPublisher.value, roomID: room.id, cutoff: cutoff)
        }
    }

    private static func active(_ items: [RoomThreadListItem], roomID: String, cutoff: Date) -> [Thread] {
        items.compactMap { item -> Thread? in
            let latest = item.latestMessageDetails?.timestamp ?? item.rootMessageDetails.timestamp
            guard latest > cutoff else { return nil }
            let firstLine = item.rootMessageDetails.message.map { String($0.characters) }?
                .split(whereSeparator: \.isNewline).first.map(String.init)
            let title = BillieThreadNames.shared.name(roomID: roomID, threadRootID: item.id) ?? firstLine ?? L10n.commonThread
            return Thread(id: item.id, title: title, latest: latest, replies: item.numberOfReplies)
        }
        .sorted { $0.latest > $1.latest }
        .prefix(5)
        .map(\.self)
    }
}

/// The active threads under a chat in the chat list, with a fold arrow.
struct BillieActiveThreadRows: View {
    let roomID: String
    let threads: [BillieActiveThreads.Thread]
    @AppStorage("billie.foldedThreadRooms") private var foldedRaw = ""

    private var isFolded: Bool {
        foldedRaw.split(separator: ",").contains(Substring(roomID))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                var set = Set(foldedRaw.split(separator: ",").map(String.init))
                if set.contains(roomID) { set.remove(roomID) } else { set.insert(roomID) }
                withAnimation(.elementDefault) { foldedRaw = set.sorted().joined(separator: ",") }
            } label: {
                HStack(spacing: 6) {
                    CompoundIcon(\.chevronRight, size: .xSmall, relativeTo: .compound.bodyXS)
                        .rotationEffect(.degrees(isFolded ? 0 : 90))
                    Text(threads.count == 1 ? "1 active thread" : "\(threads.count) active threads")
                        .font(.compound.bodyXSSemibold)
                }
                .foregroundStyle(.compound.textSecondary)
                .padding(.leading, 76)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isFolded {
                ForEach(threads) { thread in
                    Button {
                        BillieRouter.open(.thread(roomID: roomID, threadRootEventID: thread.id, focusEventID: nil))
                    } label: {
                        HStack(spacing: 8) {
                            CompoundIcon(\.threads, size: .xSmall, relativeTo: .compound.bodySM)
                                .foregroundStyle(.compound.iconSecondary)
                            Text(thread.title)
                                .font(.compound.bodySM)
                                .foregroundStyle(.compound.textPrimary)
                                .lineLimit(1)
                            Spacer(minLength: 8)
                            Text(thread.latest.formattedMinimal())
                                .font(.compound.bodyXS)
                                .foregroundStyle(.compound.textSecondary)
                        }
                        .padding(.leading, 76)
                        .padding(.trailing, 16)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.bottom, 4)
    }
}
