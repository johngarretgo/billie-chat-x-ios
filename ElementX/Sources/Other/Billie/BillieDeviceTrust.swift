//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import CryptoKit
import Foundation

/// Which of the user's devices they have verified, worked out from the server's `/keys/query` answer.
nonisolated enum BillieDeviceTrust {
    /// The IDs of the devices signed by the user's own identity, or nil when that can't be told.
    ///
    /// - Parameters:
    ///   - response: The answer to `/keys/query` for the user.
    ///   - userID: The user.
    ///   - masterKey: The user's master key as this device knows it, so the server can't swap in another identity.
    static func verifiedDeviceIDs(response: [String: Any], userID: String, masterKey: String) -> Set<String>? {
        guard let selfSigning = (response["self_signing_keys"] as? [String: Any])?[userID] as? [String: Any],
              let selfSigningKey = (selfSigning["keys"] as? [String: String])?.values.first,
              isSigned(selfSigning, by: masterKey, userID: userID),
              let devices = (response["device_keys"] as? [String: Any])?[userID] as? [String: Any] else { return nil }
        return Set(devices.compactMap { deviceID, value in
            guard let device = value as? [String: Any], device["device_id"] as? String == deviceID,
                  isSigned(device, by: selfSigningKey, userID: userID) else { return nil }
            return deviceID
        })
    }
    
    /// Whether a signed JSON object carries a valid signature by the given ed25519 key.
    static func isSigned(_ object: [String: Any], by key: String, userID: String) -> Bool {
        guard let signatures = (object["signatures"] as? [String: Any])?[userID] as? [String: String],
              let signature = signatures["ed25519:\(key)"].flatMap(decode),
              let keyData = decode(key),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else { return false }
        var signed = object
        signed["signatures"] = nil
        signed["unsigned"] = nil
        guard let canonical = try? JSONSerialization.data(withJSONObject: signed, options: [.sortedKeys, .withoutEscapingSlashes]) else { return false }
        return publicKey.isValidSignature(signature, for: canonical)
    }
    
    /// Matrix leaves out base64's padding.
    private static func decode(_ base64: String) -> Data? {
        Data(base64Encoded: base64 + String(repeating: "=", count: (4 - base64.count % 4) % 4))
    }
}
