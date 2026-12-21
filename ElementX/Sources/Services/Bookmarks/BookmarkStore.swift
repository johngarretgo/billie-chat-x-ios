//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation

/// Saved messages, stored in account data exactly as Billie Chat stores them, so both apps share one list.
///
/// The index `pl.chrome.bookmarks.index` lists bookmark ids, newest first; each bookmark is its own
/// account data event `pl.chrome.bookmark.<id>`. A removed bookmark is kept with `deleted: true`.
@Observable
final class BookmarkStore {
    struct Bookmark: Codable, Identifiable, Equatable {
        var version = 1
        let bookmark_id: String
        let uri: String
        let room_id: String
        let event_id: String
        let event_ts: Double
        let bookmarked_ts: Double
        var sender: String?
        var room_name: String?
        var body_preview: String?
        var msgtype: String?
        var deleted: Bool?
        
        var id: String { bookmark_id }
    }
    
    private struct Index: Codable {
        var version = 1
        var revision: Int
        var updated_ts: Double
        var bookmark_ids: [String]
    }
    
    static let shared = BookmarkStore()
    
    private(set) var bookmarkedEventIDs = Set<String>()
    private(set) var bookmarks = [Bookmark]()
    private(set) var isLoading = false
    
    private var readAccountData: ((String) async -> String?)?
    private var writeAccountData: ((String, String) async -> Bool)?
    
    private static let indexType = "pl.chrome.bookmarks.index"
    private static let itemPrefix = "pl.chrome.bookmark."
    
    /// Connects the store to the signed-in account and loads which messages are bookmarked.
    func configure(read: @escaping (String) async -> String?, write: @escaping (String, String) async -> Bool) {
        readAccountData = read
        writeAccountData = write
        Task { await reload() }
    }
    
    func isBookmarked(eventID: String) -> Bool {
        bookmarkedEventIDs.contains(eventID)
    }
    
    /// Reloads the index and every bookmark it lists.
    func reload() async {
        guard let readAccountData else { return }
        isLoading = true
        defer { isLoading = false }
        let index = await readIndex()
        var loaded = [Bookmark]()
        for id in index.bookmark_ids {
            if let json = await readAccountData(Self.itemPrefix + id),
               let item = try? JSONDecoder().decode(Bookmark.self, from: Data(json.utf8)),
               item.deleted != true {
                loaded.append(item)
            }
        }
        bookmarks = loaded
        bookmarkedEventIDs = Set(loaded.map(\.event_id))
    }
    
    func add(roomID: String, roomName: String?, eventID: String, eventDate: Date, sender: String?, bodyPreview: String?, msgtype: String?) async -> Bool {
        guard let writeAccountData else { return false }
        let id = Self.bookmarkID(roomID: roomID, eventID: eventID)
        let item = Bookmark(bookmark_id: id,
                            uri: "matrix:roomid/\(Self.encode(roomID))/e/\(Self.encode(eventID))",
                            room_id: roomID,
                            event_id: eventID,
                            event_ts: (eventDate.timeIntervalSince1970 * 1000).rounded(),
                            bookmarked_ts: (Date().timeIntervalSince1970 * 1000).rounded(),
                            sender: sender,
                            room_name: roomName,
                            body_preview: bodyPreview.map { $0.count > 120 ? String($0.prefix(120)) + "…" : $0 },
                            msgtype: msgtype)
        guard let json = Self.json(item), await writeAccountData(Self.itemPrefix + id, json) else { return false }
        var index = await readIndex()
        if !index.bookmark_ids.contains(id) {
            index.bookmark_ids.insert(id, at: 0)
        }
        guard await writeIndex(index) else { return false }
        bookmarks.removeAll { $0.bookmark_id == id }
        bookmarks.insert(item, at: 0)
        bookmarkedEventIDs.insert(eventID)
        return true
    }
    
    func remove(roomID: String, eventID: String) async -> Bool {
        guard let writeAccountData else { return false }
        let id = Self.bookmarkID(roomID: roomID, eventID: eventID)
        var index = await readIndex()
        index.bookmark_ids.removeAll { $0 == id }
        guard await writeIndex(index) else { return false }
        if var item = bookmarks.first(where: { $0.bookmark_id == id }) {
            item.deleted = true
            if let json = Self.json(item) {
                _ = await writeAccountData(Self.itemPrefix + id, json)
            }
        }
        bookmarks.removeAll { $0.bookmark_id == id }
        bookmarkedEventIDs.remove(eventID)
        return true
    }
    
    // MARK: - Private
    
    private func readIndex() async -> Index {
        if let json = await readAccountData?(Self.indexType),
           let index = try? JSONDecoder().decode(Index.self, from: Data(json.utf8)) {
            return index
        }
        return Index(revision: 0, updated_ts: Date().timeIntervalSince1970 * 1000, bookmark_ids: [])
    }
    
    private func writeIndex(_ index: Index) async -> Bool {
        var index = index
        index.revision += 1
        index.updated_ts = (Date().timeIntervalSince1970 * 1000).rounded()
        guard let json = Self.json(index) else { return false }
        return await writeAccountData?(Self.indexType, json) ?? false
    }
    
    /// The same id Billie Chat computes (`computeBookmarkId`): a 32-bit string hash of "roomID|eventID".
    nonisolated static func bookmarkID(roomID: String, eventID: String) -> String {
        var hash: Int32 = 0
        for unit in "\(roomID)|\(eventID)".utf16 {
            hash = (hash &<< 5) &- hash &+ Int32(unit)
        }
        let hex = String(UInt32(bitPattern: hash), radix: 16)
        return "bmk_" + String(repeating: "0", count: max(0, 8 - hex.count)) + hex
    }
    
    private static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-_.!~*'()"))) ?? value
    }
    
    private static func json(_ value: some Encodable) -> String? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
