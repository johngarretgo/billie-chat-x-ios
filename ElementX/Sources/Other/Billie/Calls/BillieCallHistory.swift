//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation
import MatrixRustSDK

/// Billie Chat X: how each 1:1 call ended, for the call card in the timeline (same rules as Billie Chat's
/// `getCallOutcome`). Answers and hang-ups are recorded live by `BillieDirectCalls`; calls from before
/// the app saw them are looked up once from the server, after their invite.
@MainActor @Observable
final class BillieCallHistory {
    static let shared = BillieCallHistory()

    struct Record: Codable, Equatable {
        var answerTimestamp: Double?
        var hangupTimestamp: Double?
        var hangupSender: String?
        var rejected = false
    }

    enum Outcome: Equatable {
        case ringing, ongoing, ended(seconds: Int?), missed, noAnswer, declined
    }

    private(set) var records: [String: Record]
    @ObservationIgnored private var lookedUp: Set<String> = []
    @ObservationIgnored private static let storageKey = "billie.callHistory.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let stored = try? JSONDecoder().decode([String: Record].self, from: data) {
            records = stored
        } else {
            records = [:]
        }
    }

    // MARK: - Recording

    func record(callID: String, type: String, sender: String, timestamp: Double) {
        var record = records[callID] ?? Record()
        switch type {
        case "m.call.answer": record.answerTimestamp = record.answerTimestamp ?? timestamp
        case "m.call.hangup":
            if record.hangupTimestamp == nil {
                record.hangupTimestamp = timestamp
                record.hangupSender = sender
            }
        case "m.call.reject": record.rejected = true
        default: return
        }
        guard records[callID] != record else { return }
        records[callID] = record
        save()
    }

    // MARK: - Outcome

    func outcome(callID: String, inviteTimestamp: Date, lifetime: TimeInterval, inviteSender: String, isIncoming: Bool,
                 now: Date = .now) -> Outcome {
        let record = records[callID] ?? Record()
        if record.rejected, record.answerTimestamp == nil { return .declined }
        if let answer = record.answerTimestamp {
            guard let hangup = record.hangupTimestamp else { return .ongoing }
            return .ended(seconds: max(0, Int(((hangup - answer) / 1000).rounded())))
        }
        if let sender = record.hangupSender, sender != inviteSender { return .declined }
        let expired = now > inviteTimestamp.addingTimeInterval(lifetime)
        if record.hangupTimestamp != nil || expired { return isIncoming ? .missed : .noAnswer }
        return .ringing
    }

    static func describe(_ outcome: Outcome, isIncoming: Bool) -> String {
        switch outcome {
        case .ringing: isIncoming ? "Incoming call" : "Calling…"
        case .ongoing: "In call"
        case .ended(let seconds):
            if let seconds, seconds > 0 {
                seconds >= 60 ? "Call ended · \(seconds / 60)m \(seconds % 60)s" : "Call ended · \(seconds)s"
            } else {
                "Call ended"
            }
        case .missed: "Missed call"
        case .noAnswer: "No answer"
        case .declined: "Declined"
        }
    }

    // MARK: - Server lookup

    /// Reads the events after an invite once, for a call this device never saw end.
    func lookUpIfNeeded(callID: String, inviteEventID: String, roomID: String) {
        guard !callID.isEmpty, records[callID]?.hangupTimestamp == nil, records[callID]?.rejected != true,
              !lookedUp.contains(callID) else { return }
        lookedUp.insert(callID)
        Task { await lookUp(callID: callID, inviteEventID: inviteEventID, roomID: roomID) }
    }

    private func lookUp(callID: String, inviteEventID: String, roomID: String) async {
        let path = "/_matrix/client/v3/rooms/\(Self.escape(roomID))/context/\(Self.escape(inviteEventID))?limit=40"
        guard let response = await BillieAccount.shared.clientAPI("GET", path),
              let events = response.json?["events_after"] as? [[String: Any]] else { return }
        let roomProxy = await BillieAccount.shared.room(roomID)

        // Events come oldest first. Encrypted call events can't be matched by call_id once decrypted
        // (the SDK keeps only their type), so they count until the next call's invite.
        for event in events {
            guard let type = event["type"] as? String, let eventID = event["event_id"] as? String else { continue }
            let sender = event["sender"] as? String ?? ""
            let timestamp = event["origin_server_ts"] as? Double ?? 0
            switch type {
            case "m.call.invite":
                return
            case "m.call.answer", "m.call.hangup", "m.call.reject":
                let content = event["content"] as? [String: Any]
                guard content?["call_id"] as? String == callID else { continue }
                record(callID: callID, type: type, sender: sender, timestamp: timestamp)
            case "m.room.encrypted":
                guard let roomProxy, case let .success(decrypted) = await roomProxy.loadOrFetchEventDetails(for: eventID),
                      case let .messageLike(content) = try? decrypted.content() else { continue }
                switch content {
                case .callInvite: return
                case .callAnswer: record(callID: callID, type: "m.call.answer", sender: sender, timestamp: timestamp)
                case .callHangup: record(callID: callID, type: "m.call.hangup", sender: sender, timestamp: timestamp)
                default: continue
                }
            default:
                continue
            }
            if records[callID]?.hangupTimestamp != nil || records[callID]?.rejected == true { return }
        }
    }

    private func save() {
        // Keep the newest 300 calls.
        if records.count > 300 {
            let keep = records.sorted { ($0.value.answerTimestamp ?? $0.value.hangupTimestamp ?? 0) > ($1.value.answerTimestamp ?? $1.value.hangupTimestamp ?? 0) }.prefix(300)
            records = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    private static func escape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) ?? value
    }
}
