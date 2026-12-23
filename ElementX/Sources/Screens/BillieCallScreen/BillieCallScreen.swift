//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
@preconcurrency import LiveKitWebRTC
import SwiftUI

/// Shows the 1:1 call screen in its own window above the app, so it stays up while you move around the app.
final class BillieCallWindow {
    static let shared = BillieCallWindow()
    private var window: UIWindow?
    var mediaProvider: MediaProviderProtocol?

    func show() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes
              .compactMap({ $0 as? UIWindowScene })
              .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert - 1
        let host = UIHostingController(rootView: BillieCallScreen(mediaProvider: mediaProvider))
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.makeKeyAndVisible()
        self.window = window
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}

struct BillieCallScreen: View {
    let mediaProvider: MediaProviderProtocol?
    private let calls = BillieDirectCalls.shared

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let call = calls.call {
                content(call)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func content(_ call: BillieDirectCalls.Call) -> some View {
        let showsRemoteVideo = call.isVideo && call.isPeerCameraOn && calls.session?.remoteVideoTrack != nil && isConnected(call)
        ZStack {
            if showsRemoteVideo, let track = calls.session?.remoteVideoTrack {
                BillieVideoView(track: track, isMirrored: false)
                    .ignoresSafeArea()
            }

            VStack(spacing: 16) {
                if !showsRemoteVideo {
                    Spacer()
                    LoadableAvatarImage(url: call.peerAvatarURL, name: call.peerName, contentID: call.peerUserID,
                                        avatarSize: .user(on: .dmDetails), mediaProvider: mediaProvider)
                        .scaleEffect(1.3)
                        .padding(.bottom, 12)
                }
                Text(call.peerName)
                    .font(.compound.headingLGBold)
                    .foregroundStyle(.white)
                    .shadow(radius: showsRemoteVideo ? 4 : 0)
                status(call)
                    .shadow(radius: showsRemoteVideo ? 4 : 0)
                Spacer()
                controls(call)
                    .padding(.bottom, 32)
            }
            .padding(.horizontal, 24)
            .padding(.top, showsRemoteVideo ? 16 : 0)

            if call.isCameraOn, let local = calls.session?.localVideoTrack {
                BillieVideoView(track: local, isMirrored: true)
                    .frame(width: 110, height: 160)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.4), lineWidth: 1))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(16)
            }
        }
    }

    private func status(_ call: BillieDirectCalls.Call) -> some View {
        Group {
            switch call.phase {
            case .ringing:
                Text(call.direction == .outgoing ? "Calling…" : (call.isVideo ? "Incoming video call" : "Incoming voice call"))
            case .connecting:
                Text("Connecting…")
            case .connected(let since):
                SwiftUI.TimelineView(.periodic(from: since, by: 1)) { context in
                    Text(Self.duration(from: since, to: context.date))
                        .monospacedDigit()
                }
            case .ended(let reason):
                Text(reason)
            }
        }
        .font(.compound.bodyLG)
        .foregroundStyle(.white.opacity(0.8))
    }

    @ViewBuilder
    private func controls(_ call: BillieDirectCalls.Call) -> some View {
        switch call.phase {
        case .ringing where call.direction == .incoming:
            HStack(spacing: 64) {
                roundButton(icon: \.endCall, label: "Decline", color: .red) { Task { await calls.decline() } }
                roundButton(icon: call.isVideo ? \.videoCallSolid : \.voiceCallSolid, label: "Accept", color: .green) {
                    Task { await calls.accept() }
                }
            }
        case .ended:
            roundButton(icon: \.close, label: "Close", color: .gray) { calls.dismiss() }
        default:
            VStack(spacing: 24) {
                HStack(spacing: 24) {
                    toggleButton(icon: call.isMuted ? \.micOffSolid : \.micOnSolid, label: call.isMuted ? "Unmute" : "Mute", isOn: call.isMuted) {
                        calls.toggleMute()
                    }
                    toggleButton(icon: call.isCameraOn ? \.videoCallSolid : \.videoCallOffSolid, label: call.isCameraOn ? "Camera off" : "Camera on",
                                 isOn: call.isCameraOn) {
                        calls.toggleCamera()
                    }
                    if call.isCameraOn {
                        toggleButton(icon: \.switchCameraSolid, label: "Flip", isOn: false) { calls.switchCamera() }
                    }
                    toggleButton(icon: \.audio, label: "Speaker", isOn: call.isSpeakerOn) { calls.toggleSpeaker() }
                }
                roundButton(icon: \.endCall, label: "End", color: .red) { Task { await calls.hangUp() } }
            }
        }
    }

    private func roundButton(icon: KeyPath<CompoundIcons, Image>, label: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                CompoundIcon(icon, size: .medium, relativeTo: .compound.headingLG)
                    .foregroundStyle(.white)
                    .frame(width: 68, height: 68)
                    .background(Circle().fill(color))
                Text(label)
                    .font(.compound.bodySM)
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func toggleButton(icon: KeyPath<CompoundIcons, Image>, label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                CompoundIcon(icon, size: .small, relativeTo: .compound.bodyLG)
                    .foregroundStyle(isOn ? .black : .white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(isOn ? Color.white : Color.white.opacity(0.18)))
                Text(label)
                    .font(.compound.bodyXS)
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func isConnected(_ call: BillieDirectCalls.Call) -> Bool {
        if case .connected = call.phase { return true }
        return false
    }

    static func duration(from start: Date, to now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// Draws a WebRTC video track.
struct BillieVideoView: UIViewRepresentable {
    let track: LKRTCVideoTrack
    let isMirrored: Bool

    func makeUIView(context: Context) -> LKRTCMTLVideoView {
        let view = LKRTCMTLVideoView(frame: .zero)
        view.videoContentMode = .scaleAspectFill
        if isMirrored { view.transform = CGAffineTransform(scaleX: -1, y: 1) }
        track.add(view)
        context.coordinator.track = track
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: LKRTCMTLVideoView, context: Context) {
        guard context.coordinator.track !== track else { return }
        context.coordinator.track?.remove(view)
        track.add(view)
        context.coordinator.track = track
    }

    static func dismantleUIView(_ view: LKRTCMTLVideoView, coordinator: Coordinator) {
        coordinator.track?.remove(view)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var track: LKRTCVideoTrack?
        weak var view: LKRTCMTLVideoView?
    }
}
