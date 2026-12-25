//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation

/// The "What's on your mind?" message shown with the user's presence, the same one Billie Chat sets.
///
/// The server keeps a message per device and shows the newest, so this device only ever sends one that was written here;
/// repeating one written in another app would bring it back after that app changes it.
@Observable
final class BillieStatusMessage {
    static let shared = BillieStatusMessage()
    
    private(set) var text = ""
    
    typealias Request = (_ method: String, _ path: String, _ body: [String: Any]?) async -> (status: Int, json: [String: Any]?)?
    
    @ObservationIgnored private let request: Request
    @ObservationIgnored private let ownUserID: () -> String?
    /// The message this device last sent.
    private var sentText: String? {
        get { UserDefaults.standard.string(forKey: sentTextKey) }
        set { UserDefaults.standard.set(newValue, forKey: sentTextKey) }
    }
    
    private var sentTextKey: String { "billie.sentStatusMessage.\(ownUserID() ?? "")" }
    
    @ObservationIgnored private var presence = ClientProxyPresence.online
    /// Requests go one after the other, so a presence update can't put back a message that was just changed.
    @ObservationIgnored private var lastRequest: Task<Void, Never>?
    
    init(ownUserID: @escaping () -> String? = { BillieAccount.shared.userID },
         request: @escaping Request = { await BillieAccount.shared.clientAPI($0, $1, body: $2) }) {
        self.ownUserID = ownUserID
        self.request = request
    }
    
    func reset() {
        text = ""
    }
    
    /// Reads the message from the server, as it may have been changed in another app.
    func load() async {
        await enqueue { await $0.fetch() }
    }
    
    /// Tells the server the user's presence right away, keeping the message.
    func send(_ presence: ClientProxyPresence) async {
        self.presence = presence
        await enqueue { status in
            // Without knowing the message, or with one from another app, leave it to the next sync, which carries the
            // presence too (within half a minute) and doesn't touch the message.
            guard await status.fetch(), status.text.isEmpty || status.text == status.sentText else { return }
            _ = await status.put(status.text)
        }
    }
    
    /// Changes the message; an empty one removes it.
    func save(_ newText: String) async -> Bool {
        let newText = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        var isSaved = false
        await enqueue { status in
            isSaved = await status.put(newText)
            guard isSaved else { return }
            status.text = newText
            status.sentText = newText
        }
        return isSaved
    }
    
    // MARK: - Private
    
    private func enqueue(_ work: @escaping (BillieStatusMessage) async -> Void) async {
        let previous = lastRequest
        let task = Task {
            await previous?.value
            await work(self)
        }
        lastRequest = task
        await task.value
    }
    
    private var path: String? {
        ownUserID().map { "/_matrix/client/v3/presence/\(BillieAccount.encode($0))/status" }
    }
    
    @discardableResult
    private func fetch() async -> Bool {
        guard let path, let result = await request("GET", path, nil), result.status == 200, let json = result.json else { return false }
        text = json["status_msg"] as? String ?? ""
        return true
    }
    
    private func put(_ message: String) async -> Bool {
        guard let path else { return false }
        let value = switch presence {
        case .online: "online"
        case .unavailable: "unavailable"
        case .offline: "offline"
        }
        let result = await request("PUT", path, ["presence": value, "status_msg": message])
        return result.map { (200..<300).contains($0.status) } ?? false
    }
}
