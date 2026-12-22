//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import AVFoundation
@preconcurrency import LiveKitWebRTC
import SwiftUI

/// One peer-to-peer WebRTC connection for a 1:1 call: microphone, optional camera, and the remote media.
final class BillieWebRTCSession: NSObject {
    enum Event {
        case localCandidate(BillieCallSignaling.Candidate)
        case connected
        case disconnected
        case failed
        case remoteVideo(LKRTCVideoTrack)
        /// The connection wants a new offer/answer (e.g. after the camera was turned on).
        case negotiationNeeded
    }

    enum SessionError: Error { case noPeerConnection, noDescription }

    private static let factory: LKRTCPeerConnectionFactory = {
        LKRTCInitializeSSL()
        return LKRTCPeerConnectionFactory(encoderFactory: LKRTCDefaultVideoEncoderFactory(),
                                          decoderFactory: LKRTCDefaultVideoDecoderFactory())
    }()

    private(set) var localVideoTrack: LKRTCVideoTrack?
    private(set) var remoteVideoTrack: LKRTCVideoTrack?
    private var peerConnection: LKRTCPeerConnection?
    private var audioTrack: LKRTCAudioTrack?
    private var capturer: LKRTCCameraVideoCapturer?
    private var isUsingFrontCamera = true
    private var isRestartingCapture = false
    private var hasRemoteDescription = false
    private var pendingRemoteCandidates: [BillieCallSignaling.Candidate] = []
    private let onEvent: (Event) -> Void

    init(iceServers: [LKRTCIceServer], isVideo: Bool, onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        super.init()

        Self.configureAudioSession(isVideo: isVideo)

        let configuration = LKRTCConfiguration()
        configuration.iceServers = iceServers
        configuration.sdpSemantics = .unifiedPlan
        configuration.continualGatheringPolicy = .gatherContinually
        let constraints = LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: ["DtlsSrtpKeyAgreement": "true"])
        peerConnection = Self.factory.peerConnection(with: configuration, constraints: constraints, delegate: self)

        let audioSource = Self.factory.audioSource(with: LKRTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        let audioTrack = Self.factory.audioTrack(with: audioSource, trackId: "billie-audio")
        peerConnection?.add(audioTrack, streamIds: [BillieCallSignaling.streamID])
        self.audioTrack = audioTrack

        if isVideo {
            startCamera()
        }
    }

    // MARK: - Offer / answer

    func makeOffer() async throws -> String {
        guard let peerConnection else { throw SessionError.noPeerConnection }
        let offer = try await peerConnection.offer(for: Self.offerConstraints)
        try await peerConnection.setLocalDescription(offer)
        return offer.sdp
    }

    /// Sets the remote offer and returns the local answer.
    func answer(offer sdp: String) async throws -> String {
        guard let peerConnection else { throw SessionError.noPeerConnection }
        try await peerConnection.setRemoteDescription(LKRTCSessionDescription(type: .offer, sdp: sdp))
        didSetRemoteDescription()
        let answer = try await peerConnection.answer(for: Self.offerConstraints)
        try await peerConnection.setLocalDescription(answer)
        return answer.sdp
    }

    func setRemoteAnswer(_ sdp: String) async throws {
        guard let peerConnection else { throw SessionError.noPeerConnection }
        try await peerConnection.setRemoteDescription(LKRTCSessionDescription(type: .answer, sdp: sdp))
        didSetRemoteDescription()
    }

    func addRemoteCandidates(_ candidates: [BillieCallSignaling.Candidate]) {
        guard hasRemoteDescription else {
            pendingRemoteCandidates += candidates
            return
        }
        for candidate in candidates {
            let iceCandidate = LKRTCIceCandidate(sdp: candidate.candidate, sdpMLineIndex: candidate.sdpMLineIndex, sdpMid: candidate.sdpMid)
            peerConnection?.add(iceCandidate) { error in
                if let error { MXLog.error("Call: failed adding a remote candidate: \(error)") }
            }
        }
    }

    private func didSetRemoteDescription() {
        hasRemoteDescription = true
        let pending = pendingRemoteCandidates
        pendingRemoteCandidates = []
        addRemoteCandidates(pending)
    }

    // MARK: - Controls

    func setMuted(_ isMuted: Bool) {
        audioTrack?.isEnabled = !isMuted
    }

    /// Turns the camera on or off; returns true when a new track was added (needs renegotiation).
    @discardableResult
    func setCameraEnabled(_ isEnabled: Bool) -> Bool {
        if let localVideoTrack {
            localVideoTrack.isEnabled = isEnabled
            if isEnabled { startCapture() } else { capturer?.stopCapture() }
            return false
        }
        guard isEnabled else { return false }
        startCamera()
        return true
    }

    func switchCamera() {
        guard !isRestartingCapture else { return }
        isUsingFrontCamera.toggle()
        startCapture()
    }

    func setSpeaker(_ isOn: Bool) {
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(isOn ? .speaker : .none)
    }

    func close() {
        capturer?.stopCapture()
        capturer = nil
        localVideoTrack = nil
        remoteVideoTrack = nil
        peerConnection?.close()
        peerConnection = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: - Private

    private static let offerConstraints = LKRTCMediaConstraints(mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": "true"],
                                                                optionalConstraints: nil)

    private static func configureAudioSession(isVideo: Bool) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord,
                                    mode: isVideo ? .videoChat : .voiceChat,
                                    options: isVideo ? [.allowBluetoothHFP, .defaultToSpeaker] : [.allowBluetoothHFP])
            try session.setActive(true)
        } catch {
            MXLog.error("Call: audio session setup failed: \(error)")
        }
    }

    private func startCamera() {
        let videoSource = Self.factory.videoSource()
        capturer = LKRTCCameraVideoCapturer(delegate: videoSource)
        let track = Self.factory.videoTrack(with: videoSource, trackId: "billie-video")
        peerConnection?.add(track, streamIds: [BillieCallSignaling.streamID])
        localVideoTrack = track
        startCapture()
    }

    private func startCapture() {
        guard let capturer else { return }
        let position: AVCaptureDevice.Position = isUsingFrontCamera ? .front : .back
        guard let device = LKRTCCameraVideoCapturer.captureDevices().first(where: { $0.position == position })
            ?? LKRTCCameraVideoCapturer.captureDevices().first else { return }
        // A 720p-or-smaller format keeps the call light on mobile data.
        let formats = LKRTCCameraVideoCapturer.supportedFormats(for: device)
        let format = formats.last { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width <= 1280 } ?? formats.first
        guard let format else { return }
        let fps = Int(min(30, format.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30))
        // The capture session takes one camera at a time: starting the other before the first stops throws.
        guard !isRestartingCapture else { return }
        isRestartingCapture = true
        capturer.stopCapture { [weak self] in
            capturer.startCapture(with: device, format: format, fps: fps) { _ in
                Task { @MainActor in self?.isRestartingCapture = false }
            }
        }
    }

    fileprivate func handle(_ event: Event) {
        if case .remoteVideo(let track) = event { remoteVideoTrack = track }
        onEvent(event)
    }
}

extension BillieWebRTCSession: LKRTCPeerConnectionDelegate {
    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange stateChanged: LKRTCSignalingState) { }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd stream: LKRTCMediaStream) { }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove stream: LKRTCMediaStream) { }

    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: LKRTCPeerConnection) {
        Task { @MainActor in self.handle(.negotiationNeeded) }
    }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceConnectionState) {
        Task { @MainActor in
            switch newState {
            case .connected, .completed: self.handle(.connected)
            case .disconnected: self.handle(.disconnected)
            case .failed: self.handle(.failed)
            default: break
            }
        }
    }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didChange newState: LKRTCIceGatheringState) { }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didGenerate candidate: LKRTCIceCandidate) {
        let value = BillieCallSignaling.Candidate(candidate: candidate.sdp, sdpMid: candidate.sdpMid, sdpMLineIndex: candidate.sdpMLineIndex)
        Task { @MainActor in self.handle(.localCandidate(value)) }
    }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didRemove candidates: [LKRTCIceCandidate]) { }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didOpen dataChannel: LKRTCDataChannel) { }

    nonisolated func peerConnection(_ peerConnection: LKRTCPeerConnection, didAdd rtpReceiver: LKRTCRtpReceiver, streams mediaStreams: [LKRTCMediaStream]) {
        guard let track = rtpReceiver.track as? LKRTCVideoTrack else { return }
        Task { @MainActor in self.handle(.remoteVideo(track)) }
    }
}
