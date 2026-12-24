//
// Copyright 2026 John Go.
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
    private static let maxPages = 5

    /// Forgets the previous account's threads.
    func reset() {
        threads.removeAll()
        loadedAt.removeAll()
    }

    /// Refreshes the threads of chats with a message in the last 2 days (at most every 2 minutes per chat).
    func refresh(rooms: [(id: String, lastMessageDate: Date?)]) async {
        let cutoff = Date.now.addingTimeInterval(-Self.window)
        let recent = rooms.filter { ($0.lastMessageDate ?? .distantPast) > cutoff }.prefix(20)

        for room in recent {
            if let last = loadedAt[room.id], Date.now.timeIntervalSince(last) < Self.refreshInterval { continue }
            loadedAt[room.id] = .now

            guard let replies = await Self.recentThreadReplies(roomID: room.id, cutoff: cutoff) else { continue }
            await BillieThreadNames.shared.load(roomID: room.id)
            if !replies.isEmpty {
                await BillieThreadSummaries.shared.load(roomID: room.id)
            }
            threads[room.id] = replies
                .sorted { $0.value.latest > $1.value.latest }
                .prefix(5)
                .map { rootID, activity in
                    let title = BillieThreadNames.shared.name(roomID: room.id, threadRootID: rootID)
                        ?? BillieThreadSummaries.shared.rootTitle(roomID: room.id, rootEventID: rootID)
                        ?? L10n.commonThread
                    return Thread(id: rootID, title: title, latest: activity.latest, replies: activity.count)
                }
        }
    }

    /// The threads with a reply since `cutoff`, read from the room's recent messages: a thread reply's
    /// `m.relates_to` stays readable in encrypted rooms. The server's thread list can't be used for this,
    /// as it leaves out the latest reply of older threads.
    private static func recentThreadReplies(roomID: String, cutoff: Date) async -> [String: (latest: Date, count: UInt)]? {
        var replies: [String: (latest: Date, count: UInt)] = [:]
        var from: String?
        for _ in 0..<maxPages {
            var path = "/_matrix/client/v3/rooms/\(BillieAccount.encode(roomID))/messages?dir=b&limit=100"
            if let from { path += "&from=\(BillieAccount.encode(from))" }
            guard let result = await BillieAccount.shared.clientAPI("GET", path),
                  result.status == 200, let json = result.json else {
                return from == nil ? nil : replies
            }
            let events = json["chunk"] as? [[String: Any]] ?? []
            var reachedCutoff = events.isEmpty
            for event in events {
                guard let timestamp = event["origin_server_ts"] as? Double else { continue }
                let date = Date(timeIntervalSince1970: timestamp / 1000)
                if date < cutoff {
                    reachedCutoff = true
                    continue
                }
                guard let content = event["content"] as? [String: Any],
                      let relation = content["m.relates_to"] as? [String: Any],
                      relation["rel_type"] as? String == "m.thread",
                      let rootID = relation["event_id"] as? String else { continue }
                let previous = replies[rootID]
                replies[rootID] = (max(previous?.latest ?? date, date), (previous?.count ?? 0) + 1)
            }
            guard !reachedCutoff, let end = json["end"] as? String else { break }
            from = end
        }
        return replies
    }
}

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
