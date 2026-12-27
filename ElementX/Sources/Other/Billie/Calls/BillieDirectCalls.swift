//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import AudioToolbox
@preconcurrency import LiveKitWebRTC
import MatrixRustSDK
import SwiftUI

/// Billie Chat X: 1:1 voice and video calls in direct chats, using the classic Matrix call events, so they work with Billie Chat.
/// Media goes straight between the two phones (WebRTC), through the homeserver's TURN relay when it has one.
@Observable
final class BillieDirectCalls {
    enum Direction { case outgoing, incoming }

    enum Phase: Equatable {
        case ringing
        case connecting
        case connected(since: Date)
        case ended(String)
    }

    struct Call {
        let callID: String
        let roomID: String
        let peerUserID: String
        let peerName: String
        let peerAvatarURL: URL?
        let direction: Direction
        var isVideo: Bool
        var phase: Phase
        var peerPartyID: String?
        var offerSDP: String?
        var isMuted = false
        var isCameraOn: Bool
        var isSpeakerOn: Bool
        /// False while the other side says its camera is off (its last video frame would otherwise stay frozen on screen).
        var isPeerCameraOn = true
    }

    static let shared = BillieDirectCalls()

    private(set) var call: Call?
    private(set) var session: BillieWebRTCSession?

    /// Our own party id for this app run (each device is its own party).
    private let partyID = BillieCallSignaling.makeID()
    private var roomsProvider: (() -> [Room])?
    private var roomProvider: ((String) -> Room?)?
    private var ownUserID = ""
    private var subscriptions: [String: [TaskHandle]] = [:]
    private var pendingLocalCandidates: [BillieCallSignaling.Candidate] = []
    /// The caller's candidates that arrive while we're still ringing (no connection yet).
    private var earlyRemoteCandidates: [BillieCallSignaling.Candidate] = []
    private var candidateFlushTask: Task<Void, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var ringTask: Task<Void, Never>?
    private var refreshTask: Task<Void, Never>?
    private var isNegotiating = false

    /// The app stays awake in the background during a connected call.
    var isConnected: Bool {
        if case .connected = call?.phase { true } else { false }
    }

    // MARK: - Setup

    func configure(ownUserID: String, rooms: @escaping () -> [Room], room: @escaping (String) -> Room?) {
        self.ownUserID = ownUserID
        roomsProvider = rooms
        roomProvider = room
        subscriptions.removeAll()
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            // DMs made later are picked up on the next pass.
            while !Task.isCancelled {
                await self?.subscribeToDirectChats()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func subscribeToDirectChats() async {
        guard let roomsProvider else { return }
        for room in roomsProvider() where subscriptions[room.id()] == nil {
            guard room.joinedMembersCount() == 2, await room.isDirect() else { continue }
            let roomID = room.id()
            subscriptions[roomID] = BillieCallSignaling.EventType.allCases.map { type in
                room.subscribeToMessageLikeEvents(eventType: messageLikeEventTypeFromString(s: type.rawValue),
                                                  listener: BillieCallEventListener(roomID: roomID) { [weak self] incoming in
                                                      Task { @MainActor in self?.handle(incoming) }
                                                  })
            }
        }
    }

    // MARK: - Actions

    func startCall(roomID: String, isVideo: Bool) async {
        guard call == nil else { return }
        guard let room = roomProvider?(roomID),
              let peer = try? await room.members().nextChunk(chunkSize: 10)?.first(where: { $0.userId != ownUserID && $0.membership == .join }) else {
            MXLog.error("Call: no one to call in \(roomID)")
            return
        }
        let callID = BillieCallSignaling.makeID()
        call = Call(callID: callID, roomID: roomID, peerUserID: peer.userId, peerName: peer.displayName ?? peer.userId,
                    peerAvatarURL: peer.avatarUrl.flatMap(URL.init(string:)), direction: .outgoing, isVideo: isVideo,
                    phase: .ringing, isCameraOn: isVideo, isSpeakerOn: isVideo)
        BillieCallWindow.shared.show()

        let session = await makeSession(isVideo: isVideo)
        do {
            let sdp = try await session.makeOffer()
            guard self.call?.callID == callID else { return }
            await send(.invite, BillieCallSignaling.invite(callID: callID, partyID: partyID, sdp: sdp, invitee: peer.userId, isVideo: isVideo), roomID: roomID)
            scheduleTimeout(callID: callID, reason: "No answer")
        } catch {
            MXLog.error("Call: failed starting: \(error)")
            end("Call failed")
        }
    }

    func accept() async {
        guard var call, call.direction == .incoming, call.phase == .ringing, let offer = call.offerSDP else { return }
        stopRinging()
        call.phase = .connecting
        self.call = call
        let session = await makeSession(isVideo: call.isVideo)
        do {
            let sdp = try await session.answer(offer: offer)
            await send(.answer, BillieCallSignaling.answer(callID: call.callID, partyID: partyID, sdp: sdp, isVideo: call.isVideo), roomID: call.roomID)
            scheduleTimeout(callID: call.callID, reason: "Couldn't connect to the other device", after: 30)
        } catch {
            MXLog.error("Call: failed answering: \(error)")
            await hangUp(reason: "ice_failed")
        }
    }

    func decline() async {
        guard let call, call.direction == .incoming, call.phase == .ringing else { return }
        await send(.reject, BillieCallSignaling.reject(callID: call.callID, partyID: partyID), roomID: call.roomID)
        end("Declined")
    }

    func hangUp(reason: String = "user_hangup", message: String = "Call ended") async {
        guard let call else { return }
        if case .ended = call.phase {
            dismiss()
            return
        }
        await send(.hangup, BillieCallSignaling.hangup(callID: call.callID, partyID: partyID, reason: reason), roomID: call.roomID)
        end(message)
    }

    func toggleMute() {
        guard var call else { return }
        call.isMuted.toggle()
        session?.setMuted(call.isMuted)
        self.call = call
    }

    func toggleCamera() {
        guard var call else { return }
        call.isCameraOn.toggle()
        session?.setCameraEnabled(call.isCameraOn)
        if call.isCameraOn { call.isVideo = true }
        self.call = call
        if case .connected = call.phase {
            let content = BillieCallSignaling.metadataChanged(callID: call.callID, partyID: partyID, isCameraOn: call.isCameraOn)
            Task { await send(.metadataChanged, content, roomID: call.roomID) }
        }
    }

    func switchCamera() {
        session?.switchCamera()
    }

    func toggleSpeaker() {
        guard var call else { return }
        call.isSpeakerOn.toggle()
        session?.setSpeaker(call.isSpeakerOn)
        self.call = call
    }

    /// Closes the call screen after a call ended.
    func dismiss() {
        call = nil
        BillieCallWindow.shared.hide()
    }

    // MARK: - Incoming events

    private func handle(_ incoming: BillieCallEventListener.Incoming) {
        guard let event = BillieCallSignaling.parse(type: incoming.type, content: incoming.content) else { return }
        BillieCallHistory.shared.record(callID: event.callID, type: incoming.type, sender: incoming.sender, timestamp: Double(incoming.timestamp))

        if incoming.sender == ownUserID {
            handleOwnEvent(event)
            return
        }

        if case let .invite(callID, peerPartyID, sdp, isVideo, lifetime, invitee) = event {
            handleInvite(callID: callID, peerPartyID: peerPartyID, sdp: sdp, isVideo: isVideo, lifetime: lifetime,
                         invitee: invitee, roomID: incoming.roomID, sender: incoming.sender, timestamp: incoming.timestamp)
            return
        }

        guard var call, call.callID == event.callID, call.roomID == incoming.roomID else { return }
        if let videoMuted = BillieCallSignaling.peerVideoMuted(in: incoming.content), call.isPeerCameraOn == videoMuted {
            call.isPeerCameraOn = !videoMuted
            self.call = call
        }
        // Once a party is chosen, other devices of the same person are ignored.
        if let peerPartyID = call.peerPartyID, peerPartyID != event.partyID, !(event.partyID.isEmpty) { return }

        switch event {
        case .answer(_, let peerPartyID, let sdp):
            guard call.direction == .outgoing, call.peerPartyID == nil else { return }
            call.peerPartyID = peerPartyID
            call.phase = .connecting
            self.call = call
            scheduleTimeout(callID: call.callID, reason: "Couldn't connect to the other device", after: 30)
            Task {
                await send(.selectAnswer, BillieCallSignaling.selectAnswer(callID: call.callID, partyID: partyID, selectedPartyID: peerPartyID),
                           roomID: call.roomID)
                do {
                    try await session?.setRemoteAnswer(sdp)
                } catch {
                    MXLog.error("Call: bad answer: \(error)")
                    await hangUp(reason: "ice_failed")
                }
            }
        case .candidates(_, _, let candidates):
            if let session {
                session.addRemoteCandidates(candidates)
            } else {
                earlyRemoteCandidates += candidates
            }
        case .hangup(_, _, let reason):
            end(reason == "user_busy" ? "Busy" : (call.phase == .ringing && call.direction == .incoming ? "Missed call" : "Call ended"))
        case .reject:
            end("Declined")
        case .selectAnswer(_, _, let selectedPartyID):
            if selectedPartyID != partyID { end("Answered on another device") }
        case .negotiate(_, _, let type, let sdp):
            Task { await handleNegotiate(type: type, sdp: sdp) }
        case .metadataChanged:
            break // The camera state was read above.
        case .invite:
            break
        }
    }

    private func handleInvite(callID: String, peerPartyID: String, sdp: String, isVideo: Bool, lifetime: Int,
                              invitee: String?, roomID: String, sender: String, timestamp: UInt64) {
        let age = Date.now.timeIntervalSince1970 * 1000 - Double(timestamp)
        guard age < Double(lifetime), invitee == nil || invitee == ownUserID else { return }
        guard call == nil else {
            if call?.callID != callID {
                Task { await send(.hangup, BillieCallSignaling.hangup(callID: callID, partyID: partyID, reason: "user_busy"), roomID: roomID) }
            }
            return
        }
        call = Call(callID: callID, roomID: roomID, peerUserID: sender, peerName: sender, peerAvatarURL: nil, direction: .incoming,
                    isVideo: isVideo, phase: .ringing, peerPartyID: peerPartyID, offerSDP: sdp, isCameraOn: isVideo, isSpeakerOn: isVideo)
        BillieCallWindow.shared.show()
        startRinging()
        scheduleTimeout(callID: callID, reason: "Missed call", after: max(1, (Double(lifetime) - age) / 1000))
        Task { await loadPeerProfile(callID: callID, roomID: roomID, userID: sender) }
    }

    /// Our own events from another device: an answer or decline there stops the ringing here.
    private func handleOwnEvent(_ event: BillieCallSignaling.Event) {
        guard event.partyID != partyID, let call, call.callID == event.callID, call.direction == .incoming, call.phase == .ringing else { return }
        switch event {
        case .answer: end("Answered on another device")
        case .reject, .hangup: end("Declined on another device")
        default: break
        }
    }

    private func handleNegotiate(type: String, sdp: String) async {
        guard let call, let session else { return }
        do {
            if type == "offer" {
                let answer = try await session.answer(offer: sdp)
                await send(.negotiate, BillieCallSignaling.negotiate(callID: call.callID, partyID: partyID, type: "answer", sdp: answer, isCameraOn: call.isCameraOn), roomID: call.roomID)
                if BillieCallSignaling.sdpHasVideo(sdp), var updated = self.call {
                    updated.isVideo = true
                    self.call = updated
                }
            } else {
                try await session.setRemoteAnswer(sdp)
                isNegotiating = false
            }
        } catch {
            MXLog.error("Call: renegotiation failed: \(error)")
        }
    }

    // MARK: - Session

    private func makeSession(isVideo: Bool) async -> BillieWebRTCSession {
        let iceServers = await Self.iceServers()
        let session = BillieWebRTCSession(iceServers: iceServers, isVideo: isVideo) { [weak self] event in
            self?.handleSessionEvent(event)
        }
        session.setSpeaker(isVideo)
        session.addRemoteCandidates(earlyRemoteCandidates)
        earlyRemoteCandidates = []
        self.session = session
        return session
    }

    private func handleSessionEvent(_ event: BillieWebRTCSession.Event) {
        guard var call else { return }
        switch event {
        case .localCandidate(let candidate):
            pendingLocalCandidates.append(candidate)
            scheduleCandidateFlush()
        case .connected:
            timeoutTask?.cancel()
            if case .connected = call.phase { return }
            call.phase = .connected(since: .now)
            self.call = call
        case .disconnected:
            break // ICE often recovers by itself; a failure follows if not.
        case .failed:
            Task { await hangUp(reason: "ice_failed", message: "Couldn't connect to the other device") }
        case .remoteVideo:
            call.isVideo = true
            self.call = call
        case .negotiationNeeded:
            // Only renegotiate mid-call (e.g. camera turned on in a voice call); the first offer/answer covers the start.
            guard case .connected = call.phase, !isNegotiating, let session else { return }
            isNegotiating = true
            Task {
                do {
                    let sdp = try await session.makeOffer()
                    await send(.negotiate, BillieCallSignaling.negotiate(callID: call.callID, partyID: partyID, type: "offer", sdp: sdp, isCameraOn: call.isCameraOn), roomID: call.roomID)
                } catch {
                    isNegotiating = false
                }
            }
        }
    }

    /// Candidates are sent in small batches, as matrix-js-sdk does, to keep the room quiet.
    private func scheduleCandidateFlush() {
        guard candidateFlushTask == nil else { return }
        candidateFlushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, let call else { return }
            let batch = pendingLocalCandidates
            pendingLocalCandidates = []
            candidateFlushTask = nil
            guard !batch.isEmpty else { return }
            await send(.candidates, BillieCallSignaling.candidates(callID: call.callID, partyID: partyID, candidates: batch), roomID: call.roomID)
        }
    }

    private func end(_ reason: String) {
        MXLog.info("Call: ended (\(reason))")
        stopRinging()
        timeoutTask?.cancel()
        candidateFlushTask?.cancel()
        candidateFlushTask = nil
        pendingLocalCandidates = []
        earlyRemoteCandidates = []
        isNegotiating = false
        session?.close()
        session = nil
        guard var call else { return }
        call.phase = .ended(reason)
        self.call = call
        let callID = call.callID
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.call?.callID == callID { self?.dismiss() }
        }
    }

    private func scheduleTimeout(callID: String, reason: String, after seconds: Double = 60) {
        timeoutTask?.cancel()
        timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, let call, call.callID == callID else { return }
            switch call.phase {
            case .ringing where call.direction == .outgoing:
                await hangUp(reason: "invite_timeout")
                end(reason)
            case .connecting:
                // Tell the other side too, or it keeps showing "Connecting…".
                await hangUp(reason: "ice_failed", message: reason)
            case .ringing:
                end(reason)
            default:
                break
            }
        }
    }

    private func send(_ type: BillieCallSignaling.EventType, _ content: [String: Any], roomID: String) async {
        guard let room = roomProvider?(roomID), let json = BillieCallSignaling.json(content) else { return }
        do {
            _ = try await room.sendRaw(eventType: type.rawValue, content: json, requestConfigOverride: nil)
        } catch {
            MXLog.error("Call: failed sending \(type.rawValue): \(error)")
        }
    }

    private func loadPeerProfile(callID: String, roomID: String, userID: String) async {
        guard let room = roomProvider?(roomID), let member = try? await room.member(userId: userID) else { return }
        guard var call, call.callID == callID else { return }
        call = Call(callID: call.callID, roomID: call.roomID, peerUserID: call.peerUserID, peerName: member.displayName ?? userID,
                    peerAvatarURL: member.avatarUrl.flatMap(URL.init(string:)), direction: call.direction, isVideo: call.isVideo,
                    phase: call.phase, peerPartyID: call.peerPartyID, offerSDP: call.offerSDP, isMuted: call.isMuted,
                    isCameraOn: call.isCameraOn, isSpeakerOn: call.isSpeakerOn)
        self.call = call
    }

    // MARK: - Ringing

    private func startRinging() {
        ringTask?.cancel()
        ringTask = Task {
            while !Task.isCancelled {
                AudioServicesPlayAlertSound(SystemSoundID(1007))
                try? await Task.sleep(for: .seconds(2.5))
            }
        }
    }

    private func stopRinging() {
        ringTask?.cancel()
        ringTask = nil
    }

    // MARK: - TURN

    /// The TURN relay, needed when the two devices can't reach each other directly: the homeserver's (`/voip/turnServer`)
    /// when it offers one, else Billie Chat's own relay (login in the git-ignored BillieLocal/billie-turn.json).
    static func iceServers() async -> [LKRTCIceServer] {
        if let result = await BillieAccount.shared.clientAPI("GET", "/_matrix/client/v3/voip/turnServer"),
           result.status == 200,
           let uris = result.json?["uris"] as? [String], !uris.isEmpty {
            MXLog.info("Call: the homeserver offers a TURN relay (\(uris.count) addresses)")
            return [LKRTCIceServer(urlStrings: uris,
                                   username: result.json?["username"] as? String,
                                   credential: result.json?["password"] as? String)]
        }
        guard let relay = BillieTurnRelay.bundled else {
            MXLog.info("Call: no TURN relay (none from the homeserver, none bundled)")
            return []
        }
        MXLog.info("Call: using Billie Chat's TURN relay (\(relay.uris.count) addresses)")
        return [LKRTCIceServer(urlStrings: relay.uris, username: relay.username, credential: relay.password)]
    }
}

/// Receives one room's call events from the SDK (decrypted) and hands them to the main actor.
final nonisolated class BillieCallEventListener: RoomMessageLikeEventsListener {
    struct Incoming: Sendable {
        let roomID: String
        let type: String
        let sender: String
        let timestamp: UInt64
        let contentJSON: String

        var content: [String: Any] {
            (try? JSONSerialization.jsonObject(with: Data(contentJSON.utf8))) as? [String: Any] ?? [:]
        }
    }

    private let roomID: String
    private let onEvent: @Sendable (Incoming) -> Void

    init(roomID: String, onEvent: @escaping @Sendable (Incoming) -> Void) {
        self.roomID = roomID
        self.onEvent = onEvent
    }

    func onEvent(event: RoomMessageLikeEvent) {
        onEvent(Incoming(roomID: roomID, type: event.eventType.description, sender: event.sender,
                         timestamp: event.timestamp, contentJSON: event.contentJson))
    }
}

/// Billie Chat's own TURN relay, for homeservers that offer none.
nonisolated struct BillieTurnRelay: Decodable {
    let uris: [String]
    let username: String
    let password: String

    static let bundled: BillieTurnRelay? = {
        guard let url = Bundle.main.url(forResource: "billie-turn", withExtension: "json", subdirectory: "BillieLocal"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(BillieTurnRelay.self, from: data)
    }()
}
