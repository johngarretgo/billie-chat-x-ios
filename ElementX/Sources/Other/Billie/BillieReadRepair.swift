//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Clears a chat that stays unread after the SDK's mark-as-read.
///
/// The SDK skips the receipt when the newest event is our own, so a count left behind by a message
/// sent from the offline queue never clears (an edit, a new own event, was the only way out).
/// This sends an unthreaded read marker on the newest event straight to the server.
enum BillieReadRepair {
    static func ensureRead(_ roomProxy: JoinedRoomProxyProtocol, isPrivate: Bool) async {
        guard isUnread(roomProxy) else { return }
        // Give the SDK's own receipt time to come back through sync first.
        try? await Task.sleep(for: .seconds(2))
        guard isUnread(roomProxy) else { return }

        let roomPath = "/_matrix/client/v3/rooms/\(BillieAccount.encode(roomProxy.id))"
        guard let latest = await BillieAccount.shared.clientAPI("GET", "\(roomPath)/messages?dir=b&limit=1"),
              let eventID = (latest.json?["chunk"] as? [[String: Any]])?.first?["event_id"] as? String else {
            MXLog.error("Read repair: could not load the newest event in \(roomProxy.id)")
            return
        }

        let body: [String: Any] = ["m.fully_read": eventID, isPrivate ? "m.read.private" : "m.read": eventID]
        let result = await BillieAccount.shared.clientAPI("POST", "\(roomPath)/read_markers", body: body)
        MXLog.info("Read repair: sent read markers in \(roomProxy.id) (status \(result?.status ?? -1))")
    }

    private static func isUnread(_ roomProxy: JoinedRoomProxyProtocol) -> Bool {
        let info = roomProxy.infoPublisher.value
        return info.unreadNotificationsCount > 0 || info.unreadMentionsCount > 0 || info.unreadMessagesCount > 0
    }
}
