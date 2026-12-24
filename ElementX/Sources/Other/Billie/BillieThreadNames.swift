//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Thread names, shared with Billie Chat: room state `com.billiechat.thread_name` keyed by the thread's
/// first message, with content `{ "name": … }`. An empty content removes the name.
@Observable
final class BillieThreadNames {
    static let shared = BillieThreadNames()
    static let eventType = "com.billiechat.thread_name"
    private static let maximumLength = 120

    private(set) var names: [String: [String: String]] = [:]
    private var loadedAt: [String: Date] = [:]

    /// Forgets the previous account's names.
    func reset() {
        names.removeAll()
        loadedAt.removeAll()
    }

    func name(roomID: String, threadRootID: String) -> String? {
        names[roomID]?[threadRootID]
    }

    /// Loads the room's thread names (at most once a minute unless forced).
    func load(roomID: String, force: Bool = false) async {
        if !force, let last = loadedAt[roomID], Date.now.timeIntervalSince(last) < 60 { return }
        loadedAt[roomID] = .now
        let path = "/_matrix/client/v3/rooms/\(BillieAccount.encode(roomID))/state"
        guard let homeserver = BillieAccount.shared.homeserver, !homeserver.isEmpty else { return }
        // The full state is an array, which `clientAPI` doesn't decode, so fetch it directly.
        guard let events = await stateEvents(path: path) else { return }
        var roomNames: [String: String] = [:]
        for event in events where event["type"] as? String == Self.eventType {
            guard let key = event["state_key"] as? String,
                  let name = (event["content"] as? [String: Any])?["name"] as? String,
                  !name.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            roomNames[key] = name.trimmingCharacters(in: .whitespaces)
        }
        names[roomID] = roomNames
    }

    /// Names a thread; an empty name removes it.
    func rename(roomID: String, threadRootID: String, to name: String) async -> Bool {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maximumLength))
        let path = "/_matrix/client/v3/rooms/\(BillieAccount.encode(roomID))/state/\(Self.eventType)/\(BillieAccount.encode(threadRootID))"
        let result = await BillieAccount.shared.clientAPI("PUT", path, body: trimmed.isEmpty ? [:] : ["name": trimmed])
        guard result?.status == 200 else { return false }
        var roomNames = names[roomID] ?? [:]
        roomNames[threadRootID] = trimmed.isEmpty ? nil : trimmed
        names[roomID] = roomNames
        return true
    }

    private func stateEvents(path: String) async -> [[String: Any]]? {
        await BillieAccount.shared.clientAPIArray("GET", path)
    }
}
