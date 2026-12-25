//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Clears a chat that stays unread after the SDK's mark-as-read.
///
/// With threads on, the SDK leaves thread replies out of a chat's own count, so a receipt on a thread reply never
/// matches and older messages stay counted. The app's receipts go to the newest event, often a thread reply. The SDK
/// also skips the receipt when the newest event is our own. This sends a main-timeline receipt on the newest message
/// outside threads, then puts the usual unthreaded markers back on the newest event. The server drops receipts that
/// repeat or go behind the one it has, so the chat is also marked read on this device (`BillieReadMarks`).
enum BillieReadRepair {
    private static let maxPages = 5
    
    static func ensureRead(_ roomProxy: JoinedRoomProxyProtocol, isPrivate: Bool) async {
        guard isUnread(roomProxy) else { return }
        let readAt = Date()
        // Give the SDK's own receipt time to come back through sync first.
        try? await Task.sleep(for: .seconds(2))
        guard isUnread(roomProxy), !BillieMarkedUnread.keptUnread.contains(roomProxy.id) else { return }

        let roomPath = "/_matrix/client/v3/rooms/\(BillieAccount.encode(roomProxy.id))"
        guard let newest = await newestEvents(roomPath: roomPath) else {
            MXLog.error("Read repair: could not load the newest event in \(roomProxy.id)")
            return
        }
        
        // A message that came after the chat was read must stay unread.
        if newest.date <= readAt {
            let info = roomProxy.infoPublisher.value
            BillieReadMarks.set(roomID: roomProxy.id,
                                date: newest.date,
                                stuck: .init(messages: info.unreadMessagesCount,
                                             mentions: info.unreadMentionsCount,
                                             notifications: info.unreadNotificationsCount))
            MXLog.info("Read repair: \(roomProxy.id) marked read on this device (stuck: \(info.unreadMessagesCount) messages)")
        }
        
        let receiptType = isPrivate ? "m.read.private" : "m.read"
        if let mainEventID = newest.main, mainEventID != newest.any {
            let path = "\(roomPath)/receipt/\(receiptType)/\(BillieAccount.encode(mainEventID))"
            let result = await BillieAccount.shared.clientAPI("POST", path, body: ["thread_id": "main"])
            MXLog.info("Read repair: sent a main timeline receipt in \(roomProxy.id) (status \(result?.status ?? -1))")
            // Let it come back through sync: the server may keep only the latest receipt.
            try? await Task.sleep(for: .seconds(3))
            guard !BillieMarkedUnread.keptUnread.contains(roomProxy.id) else { return }
        }

        let body: [String: Any] = ["m.fully_read": newest.any, receiptType: newest.any]
        let result = await BillieAccount.shared.clientAPI("POST", "\(roomPath)/read_markers", body: body)
        MXLog.info("Read repair: sent read markers in \(roomProxy.id) (status \(result?.status ?? -1)), still unread: \(isUnread(roomProxy))")
    }
    
    /// The newest event of any kind, and the newest outside threads (a reply's relation is readable in encrypted chats too).
    private static func newestEvents(roomPath: String) async -> (any: String, date: Date, main: String?)? {
        var newest: (id: String, date: Date)?
        var from: String?
        for _ in 0..<maxPages {
            let fromQuery = from.map { "&from=\(BillieAccount.encode($0))" } ?? ""
            guard let page = await BillieAccount.shared.clientAPI("GET", "\(roomPath)/messages?dir=b&limit=50\(fromQuery)"),
                  let events = page.json?["chunk"] as? [[String: Any]] else { break }
            if newest == nil, let first = events.first, let id = first["event_id"] as? String, let timestamp = first["origin_server_ts"] as? Double {
                newest = (id, Date(timeIntervalSince1970: timestamp / 1000))
            }
            let main = events.first { event in
                let relation = (event["content"] as? [String: Any])?["m.relates_to"] as? [String: Any]
                return relation?["rel_type"] as? String != "m.thread"
            }
            if let newest, let mainID = main?["event_id"] as? String { return (newest.id, newest.date, mainID) }
            guard let end = page.json?["end"] as? String, !events.isEmpty else { break }
            from = end
        }
        return newest.map { ($0.id, $0.date, nil) }
    }

    private static func isUnread(_ roomProxy: JoinedRoomProxyProtocol) -> Bool {
        let info = roomProxy.infoPublisher.value
        return info.unreadNotificationsCount > 0 || info.unreadMentionsCount > 0 || info.unreadMessagesCount > 0
    }
}
