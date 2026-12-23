//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Compound
import SwiftUI

/// Billie Chat X: a 1:1 call card, like Billie Chat's: who called, voice or video, how it went, and Call back.
/// The calls are classic `m.call.*` ones, as Billie Chat and Billie Chat X place them.
struct CallInviteRoomTimelineView: View {
    @Environment(\.timelineContext) private var context
    let timelineItem: CallInviteRoomTimelineItem
    var now: Date = .now
    
    var body: some View {
        HStack(spacing: 12) {
            LoadableAvatarImage(url: timelineItem.sender.avatarURL,
                                name: timelineItem.sender.displayName,
                                contentID: timelineItem.sender.id,
                                avatarSize: .user(on: .chats),
                                mediaProvider: context?.mediaProvider)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(timelineItem.sender.displayName ?? timelineItem.sender.id)
                    .font(.compound.bodyLGSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .lineLimit(1)
                Label {
                    Text(summary)
                } icon: {
                    CompoundIcon(timelineItem.isVideo ? \.videoCall : \.voiceCall, size: .xSmall, relativeTo: .compound.bodySM)
                }
                .font(.compound.bodySM)
                .foregroundStyle(isMissed ? .compound.textCriticalPrimary : .compound.textSecondary)
                .lineLimit(2)
            }
            
            Spacer(minLength: 8)
            
            if showsCallBack {
                Button {
                    guard let roomID = context?.viewState.roomID else { return }
                    Task { await BillieDirectCalls.shared.startCall(roomID: roomID, isVideo: timelineItem.isVideo) }
                } label: {
                    Label {
                        Text("Call back")
                    } icon: {
                        CompoundIcon(timelineItem.isVideo ? \.videoCallSolid : \.voiceCallSolid, size: .xSmall, relativeTo: .compound.bodyMDSemibold)
                    }
                    .font(.compound.bodyMDSemibold)
                    .foregroundStyle(.compound.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.compound.bgCanvasDefault, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
        .background(.compound.bgSubtleSecondary, in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: 560, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .onAppear {
            guard let roomID = context?.viewState.roomID, let eventID = timelineItem.id.eventID else { return }
            BillieCallHistory.shared.lookUpIfNeeded(callID: timelineItem.callID, inviteEventID: eventID, roomID: roomID)
        }
    }
    
    // MARK: - Private
    
    private var outcome: BillieCallHistory.Outcome {
        BillieCallHistory.shared.outcome(callID: timelineItem.callID, inviteTimestamp: timelineItem.timestamp,
                                         lifetime: timelineItem.lifetime, inviteSender: timelineItem.sender.id,
                                         isIncoming: !timelineItem.isOutgoing, now: now)
    }
    
    private var summary: String {
        let kind = timelineItem.isVideo ? "Video call" : "Voice call"
        return "\(kind) · \(BillieCallHistory.describe(outcome, isIncoming: !timelineItem.isOutgoing))"
    }
    
    private var isMissed: Bool {
        outcome == .missed
    }
    
    /// Only on calls the other person made: your own calls get no Call back.
    private var showsCallBack: Bool {
        guard !timelineItem.isOutgoing else { return false }
        return switch outcome {
        case .ringing, .ongoing: false
        default: BillieDirectCalls.shared.call == nil
        }
    }
}

struct CallInviteRoomTimelineView_Previews: PreviewProvider, TestablePreview {
    static let viewModel = TimelineViewModel.mock
    
    static var previews: some View {
        body.environmentObject(viewModel.context)
    }
    
    static var body: some View {
        VStack {
            CallInviteRoomTimelineView(timelineItem: .init(id: .randomEvent, timestamp: .mock, isEditable: false, canBeRepliedTo: false,
                                                           sender: .init(id: "@alice:matrix.org", displayName: "Alice"), isVideo: true))
            CallInviteRoomTimelineView(timelineItem: .init(id: .randomEvent, timestamp: .mock, isEditable: false, canBeRepliedTo: false,
                                                           sender: .init(id: "@me:matrix.org", displayName: "Me"), isOutgoing: true))
        }
    }
}
