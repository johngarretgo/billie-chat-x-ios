//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation

/// Account data and media uploads for the Billie features (stickers, GIFs, settings sync, invites…),
/// connected to the signed-in account by `ClientProxy`. Keys are the same ones Billie Chat uses,
/// so the web, Mac and phone apps share them.
final class BillieAccount {
    static let shared = BillieAccount()

    private var read: ((String) async -> String?)?
    private var write: ((String, String) async -> Bool)?
    private var upload: ((String, Data) async -> String?)?
    private var accessToken: (() -> String?)?
    /// Finds a joined room, for Billie features that need the SDK's decrypted view of it.
    var roomProvider: ((String) async -> JoinedRoomProxyProtocol?)?
    /// The server's account page, or its page for removing a device.
    var accountPageProvider: ((_ removingDeviceID: String?) async -> URL?)?
    /// The user's own master signing key, as this device knows it.
    var masterKeyProvider: (() async -> String?)?
    private(set) var userID: String?
    private(set) var homeserver: String?

    func configure(userID: String,
                   homeserver: String,
                   read: @escaping (String) async -> String?,
                   write: @escaping (String, String) async -> Bool,
                   upload: @escaping (String, Data) async -> String?,
                   accessToken: @escaping () -> String?) {
        self.accessToken = accessToken
        self.userID = userID
        self.homeserver = homeserver
        self.read = read
        self.write = write
        self.upload = upload
        BillieThreadSummaries.shared.reset()
        BillieThreadNames.shared.reset()
        BillieActiveThreads.shared.reset()
        BillieStatusMessage.shared.reset()
        NotificationCenter.default.post(name: .billieAccountConfigured, object: nil)
    }

    func room(_ roomID: String) async -> JoinedRoomProxyProtocol? {
        await roomProvider?(roomID)
    }
    
    /// The raw JSON of an account data event, if there is one.
    func accountData(_ type: String) async -> String? {
        await read?(type)
    }

    /// An account data event decoded as a JSON object.
    func accountDataObject(_ type: String) async -> [String: Any]? {
        guard let json = await accountData(type),
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return object
    }

    @discardableResult
    func setAccountData(_ type: String, object: [String: Any]) async -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let json = String(data: data, encoding: .utf8) else {
            return false
        }
        return await write?(type, json) ?? false
    }

    /// Calls a client-server API endpoint the Rust SDK doesn't wrap (room account data, custom room state, relations).
    ///
    /// - Parameters:
    ///   - method: The HTTP method.
    ///   - path: The path after the homeserver, e.g. `/_matrix/client/v3/…`, already percent-encoded.
    ///   - body: A JSON object to send, if any.
    /// - Returns: The status code and the decoded JSON object, or nil when the request couldn't be made.
    func clientAPI(_ method: String, _ path: String, body: [String: Any]? = nil) async -> (status: Int, json: [String: Any]?)? {
        guard let result = await clientAPIData(method, path, body: body) else { return nil }
        return (result.status, try? JSONSerialization.jsonObject(with: result.data) as? [String: Any])
    }
    
    /// Like `clientAPI`, for endpoints that answer with a JSON array (e.g. a room's full state).
    func clientAPIArray(_ method: String, _ path: String) async -> [[String: Any]]? {
        guard let result = await clientAPIData(method, path, body: nil), result.status == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: result.data) as? [[String: Any]]
    }
    
    private func clientAPIData(_ method: String, _ path: String, body: [String: Any]?) async -> (status: Int, data: Data)? {
        guard let homeserver, let base = URL(string: homeserver) else { return nil }
        for attempt in 0..<2 {
            guard let token = accessToken?(), let url = URL(string: base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) else { return nil }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            if let body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            }
            guard let (data, response) = try? await URLSession.shared.data(for: request),
                  let status = (response as? HTTPURLResponse)?.statusCode else {
                return nil
            }
            // The SDK renews the 5-minute token itself; give it a moment and retry once.
            if status == 401, attempt == 0 {
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            return (status, data)
        }
        return nil
    }
    
    static func encode(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? component
    }
    
    /// Uploads to the homeserver's media repository and returns the `mxc://` address.
    func uploadMedia(mimeType: String, data: Data) async -> String? {
        await upload?(mimeType, data)
    }
}

extension Notification.Name {
    static let billieAccountConfigured = Notification.Name("billieAccountConfigured")
}
