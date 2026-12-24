//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// "Mark unread" at a message, stored the way Billie Chat stores it: room account data `m.marked_unread`
/// with `unread: true` plus `org.billiechat.event_id` (and `org.billiechat.thread_id` inside a thread).
enum BillieMarkedUnread {
    static let type = "m.marked_unread"
    static let eventKey = "org.billiechat.event_id"
    static let threadKey = "org.billiechat.thread_id"
    
    /// Chats marked unread here and not opened again or marked read since. Every read receipt also clears the
    /// SDK's unread flag, so none are sent for these: leaving the open chat used to mark it read again.
    private(set) static var keptUnread = Set<String>()
    
    static func setKeptUnread(_ isUnread: Bool, roomID: String) {
        if isUnread { keptUnread.insert(roomID) } else { keptUnread.remove(roomID) }
    }

    static func mark(roomID: String, eventID: String, threadRootID: String?) async -> Bool {
        guard let userID = BillieAccount.shared.userID else { return false }
        var content: [String: Any] = ["unread": true, eventKey: eventID]
        if let threadRootID, threadRootID != eventID {
            content[threadKey] = threadRootID
        }
        let path = "/_matrix/client/v3/user/\(BillieAccount.encode(userID))/rooms/\(BillieAccount.encode(roomID))/account_data/\(type)"
        // Before the request, so leaving the chat meanwhile doesn't clear it.
        setKeptUnread(true, roomID: roomID)
        let result = await BillieAccount.shared.clientAPI("PUT", path, body: content)
        if result?.status != 200 { setKeptUnread(false, roomID: roomID) }
        return result?.status == 200
    }

    /// The message a room was marked unread at, if it is still marked.
    static func markedMessage(roomID: String) async -> (eventID: String, threadRootID: String?)? {
        guard let userID = BillieAccount.shared.userID else { return nil }
        let path = "/_matrix/client/v3/user/\(BillieAccount.encode(userID))/rooms/\(BillieAccount.encode(roomID))/account_data/\(type)"
        guard let result = await BillieAccount.shared.clientAPI("GET", path),
              result.status == 200,
              result.json?["unread"] as? Bool == true,
              let eventID = result.json?[eventKey] as? String else {
            return nil
        }
        return (eventID, result.json?[threadKey] as? String)
    }
}

/// Adds a sticker to the user's own pack (`im.ponies.user_emotes`), as Billie Chat's "Steal sticker" does.
enum BillieStickerPack {
    static let userPackType = "im.ponies.user_emotes"

    static func contains(url: String) async -> Bool {
        let images = (await BillieAccount.shared.accountDataObject(userPackType))?["images"] as? [String: [String: Any]] ?? [:]
        return images.values.contains { $0["url"] as? String == url }
    }

    static func add(shortcode: String, url: String, body: String, info: ImageInfo?) async -> Bool {
        var pack = await BillieAccount.shared.accountDataObject(userPackType) ?? [:]
        var images = pack["images"] as? [String: Any] ?? [:]
        var infoObject: [String: Any] = [:]
        if let width = info?.width { infoObject["w"] = width }
        if let height = info?.height { infoObject["h"] = height }
        if let mimeType = info?.mimeType { infoObject["mimetype"] = mimeType }
        if let size = info?.fileSize { infoObject["size"] = size }
        images[shortcode] = ["url": url, "body": body, "info": infoObject, "usage": ["sticker"]]
        pack["images"] = images
        return await BillieAccount.shared.setAccountData(userPackType, object: pack)
    }

    static func remove(shortcode: String) async -> Bool {
        var pack = await BillieAccount.shared.accountDataObject(userPackType) ?? [:]
        var images = pack["images"] as? [String: Any] ?? [:]
        images[shortcode] = nil
        pack["images"] = images
        return await BillieAccount.shared.setAccountData(userPackType, object: pack)
    }
}

extension MediaSourceProxy {
    /// True when the file is end-to-end encrypted (its address alone can't be reused in a pack or favourites).
    var isEncryptedFile: Bool {
        underlyingSource.toJson().contains("\"key\"")
    }
}
