//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Classic Matrix 1:1 call events (`m.call.*`, VoIP version "1"), the ones Billie Chat (matrix-js-sdk) and Element Classic use.
nonisolated enum BillieCallSignaling {
    static let version = "1"
    /// How long an invite rings, in milliseconds.
    static let inviteLifetime = 60000

    enum EventType: String, CaseIterable {
        case invite = "m.call.invite"
        case answer = "m.call.answer"
        case candidates = "m.call.candidates"
        case hangup = "m.call.hangup"
        case reject = "m.call.reject"
        case selectAnswer = "m.call.select_answer"
        case negotiate = "m.call.negotiate"
        /// Camera or microphone turned on/off mid-call (matrix-js-sdk sends the stable name; older ones the prefixed one).
        case metadataChanged = "m.call.sdp_stream_metadata_changed"
        case metadataChangedPrefixed = "org.matrix.call.sdp_stream_metadata_changed"
    }

    struct Candidate: Equatable {
        let candidate: String
        let sdpMid: String?
        let sdpMLineIndex: Int32
    }

    /// A parsed call event from the room.
    enum Event: Equatable {
        case invite(callID: String, partyID: String, sdp: String, isVideo: Bool, lifetime: Int, invitee: String?)
        case answer(callID: String, partyID: String, sdp: String)
        case candidates(callID: String, partyID: String, candidates: [Candidate])
        case hangup(callID: String, partyID: String, reason: String?)
        case reject(callID: String, partyID: String)
        case selectAnswer(callID: String, partyID: String, selectedPartyID: String)
        case negotiate(callID: String, partyID: String, type: String, sdp: String)
        case metadataChanged(callID: String, partyID: String)

        var callID: String {
            switch self {
            case .invite(let id, _, _, _, _, _), .answer(let id, _, _), .candidates(let id, _, _), .hangup(let id, _, _),
                 .reject(let id, _), .selectAnswer(let id, _, _), .negotiate(let id, _, _, _), .metadataChanged(let id, _):
                id
            }
        }

        var partyID: String {
            switch self {
            case .invite(_, let party, _, _, _, _), .answer(_, let party, _), .candidates(_, let party, _), .hangup(_, let party, _),
                 .reject(_, let party), .selectAnswer(_, let party, _), .negotiate(_, let party, _, _), .metadataChanged(_, let party):
                party
            }
        }
    }

    // MARK: - Building

    /// The id of the media stream the app sends; matches `BillieWebRTCSession`'s stream.
    static let streamID = "billie-stream"
    static let streamMetadataKey = "org.matrix.msc3077.sdp_stream_metadata"

    static func invite(callID: String, partyID: String, sdp: String, invitee: String, isVideo: Bool) -> [String: Any] {
        base(callID, partyID).merging(["lifetime": inviteLifetime,
                                       "offer": ["type": "offer", "sdp": sdp],
                                       "invitee": invitee,
                                       streamMetadataKey: streamMetadata(isVideo: isVideo)]) { $1 }
    }

    static func answer(callID: String, partyID: String, sdp: String, isVideo: Bool) -> [String: Any] {
        base(callID, partyID).merging(["answer": ["type": "answer", "sdp": sdp],
                                       streamMetadataKey: streamMetadata(isVideo: isVideo)]) { $1 }
    }

    /// Tells matrix-js-sdk (Billie Chat) that our stream is the camera and microphone, not a screen share.
    static func streamMetadata(isVideo: Bool) -> [String: Any] {
        [streamID: ["purpose": "m.usermedia", "audio_muted": false, "video_muted": !isVideo]]
    }

    static func candidates(callID: String, partyID: String, candidates: [Candidate]) -> [String: Any] {
        let list: [[String: Any]] = candidates.map { candidate in
            var entry: [String: Any] = ["candidate": candidate.candidate, "sdpMLineIndex": Int(candidate.sdpMLineIndex)]
            if let mid = candidate.sdpMid { entry["sdpMid"] = mid }
            return entry
        }
        return base(callID, partyID).merging(["candidates": list]) { $1 }
    }

    static func hangup(callID: String, partyID: String, reason: String = "user_hangup") -> [String: Any] {
        base(callID, partyID).merging(["reason": reason]) { $1 }
    }

    static func reject(callID: String, partyID: String) -> [String: Any] {
        base(callID, partyID)
    }

    static func selectAnswer(callID: String, partyID: String, selectedPartyID: String) -> [String: Any] {
        base(callID, partyID).merging(["selected_party_id": selectedPartyID]) { $1 }
    }

    /// Carries the camera state too: matrix-js-sdk keeps a stream's video hidden while its metadata says video_muted.
    static func negotiate(callID: String, partyID: String, type: String, sdp: String, isCameraOn: Bool) -> [String: Any] {
        base(callID, partyID).merging(["lifetime": inviteLifetime, "description": ["type": type, "sdp": sdp],
                                       streamMetadataKey: streamMetadata(isVideo: isCameraOn)]) { $1 }
    }

    /// Tells the other side the camera went on or off without a renegotiation.
    static func metadataChanged(callID: String, partyID: String, isCameraOn: Bool) -> [String: Any] {
        base(callID, partyID).merging([streamMetadataKey: streamMetadata(isVideo: isCameraOn)]) { $1 }
    }

    /// Whether the other side's camera stream is marked video_muted (nil when the event says nothing).
    static func peerVideoMuted(in content: [String: Any]) -> Bool? {
        let metadata = (content[streamMetadataKey] ?? content["sdp_stream_metadata"]) as? [String: Any]
        let usermedia = metadata?.values.compactMap { $0 as? [String: Any] }.first { ($0["purpose"] as? String) == "m.usermedia" }
        return usermedia?["video_muted"] as? Bool
    }

    private static func base(_ callID: String, _ partyID: String) -> [String: Any] {
        ["call_id": callID, "party_id": partyID, "version": version]
    }

    // MARK: - Parsing

    static func parse(type: String, content: [String: Any]) -> Event? {
        guard let eventType = EventType(rawValue: type), let callID = content["call_id"] as? String else { return nil }
        // Version 0 senders (very old clients) have no party id.
        let partyID = content["party_id"] as? String ?? ""

        switch eventType {
        case .invite:
            guard let offer = content["offer"] as? [String: Any], let sdp = offer["sdp"] as? String else { return nil }
            return .invite(callID: callID, partyID: partyID, sdp: sdp, isVideo: sdpHasVideo(sdp),
                           lifetime: content["lifetime"] as? Int ?? inviteLifetime, invitee: content["invitee"] as? String)
        case .answer:
            guard let answer = content["answer"] as? [String: Any], let sdp = answer["sdp"] as? String else { return nil }
            return .answer(callID: callID, partyID: partyID, sdp: sdp)
        case .candidates:
            let list = content["candidates"] as? [[String: Any]] ?? []
            let candidates = list.compactMap { entry -> Candidate? in
                // An empty candidate marks the end of gathering; nothing to add.
                guard let candidate = entry["candidate"] as? String, !candidate.isEmpty else { return nil }
                return Candidate(candidate: candidate, sdpMid: entry["sdpMid"] as? String,
                                 sdpMLineIndex: Int32(entry["sdpMLineIndex"] as? Int ?? 0))
            }
            return .candidates(callID: callID, partyID: partyID, candidates: candidates)
        case .hangup:
            return .hangup(callID: callID, partyID: partyID, reason: content["reason"] as? String)
        case .reject:
            return .reject(callID: callID, partyID: partyID)
        case .selectAnswer:
            guard let selected = content["selected_party_id"] as? String else { return nil }
            return .selectAnswer(callID: callID, partyID: partyID, selectedPartyID: selected)
        case .negotiate:
            guard let description = content["description"] as? [String: Any],
                  let type = description["type"] as? String, let sdp = description["sdp"] as? String else { return nil }
            return .negotiate(callID: callID, partyID: partyID, type: type, sdp: sdp)
        case .metadataChanged, .metadataChangedPrefixed:
            return .metadataChanged(callID: callID, partyID: partyID)
        }
    }

    /// True when the offer sends or receives video (a video call).
    static func sdpHasVideo(_ sdp: String) -> Bool {
        sdp.components(separatedBy: .newlines).contains { line in
            line.hasPrefix("m=video") && !line.hasPrefix("m=video 0 ")
        }
    }

    static func json(_ content: [String: Any]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: content) else { return nil }
        return String(data: data, encoding: .utf8)
    }
    
    static func makeID() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }
}
