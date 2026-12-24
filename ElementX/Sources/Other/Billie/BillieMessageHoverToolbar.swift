//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X for Mac: Billie Chat's toolbar over the message under the pointer: quick reacts, more reactions,
/// reply, reply in thread and the message menu.
struct BillieMessageHoverToolbar: View {
    @EnvironmentObject private var context: TimelineViewModel.Context
    
    let timelineItem: EventBasedTimelineItemProtocol
    let isInThread: Bool
    
    static let quickReacts = ["👍", "❤️", "😂", "🙏"]
    
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Self.quickReacts, id: \.self) { key in
                Button {
                    context.send(viewAction: .toggleReaction(key: key, itemID: timelineItem.id))
                } label: {
                    Text(key)
                        .font(.system(size: 20))
                        .frame(width: 34, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(BillieHoverButtonStyle())
                .help("React with \(key)")
            }
            
            Divider().frame(height: 20).padding(.horizontal, 2)
            
            iconButton(\.reactionAdd, help: "Add reaction") {
                context.send(viewAction: .displayExpressionPicker(itemID: timelineItem.id))
            }
            if timelineItem.canBeRepliedTo {
                iconButton(\.reply, help: L10n.actionReply) {
                    context.send(viewAction: .handleTimelineItemMenuAction(itemID: timelineItem.id,
                                                                           action: .reply(isThread: timelineItem.properties.isThreaded)))
                }
                if !isInThread {
                    iconButton(\.threads, help: L10n.actionReplyInThread) {
                        context.send(viewAction: .handleTimelineItemMenuAction(itemID: timelineItem.id, action: .replyInThread))
                    }
                }
            }
            iconButton(\.overflowHorizontal, help: "More") {
                context.send(viewAction: .displayTimelineItemMenu(itemID: timelineItem.id))
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.compound.bgCanvasDefault))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.compound.borderInteractiveSecondary, lineWidth: 1))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }
    
    private func iconButton(_ icon: KeyPath<CompoundIcons, Image>, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            CompoundIcon(icon, size: .custom(22), relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconSecondary)
                .frame(width: 34, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(BillieHoverButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// A plain button that highlights under the pointer.
struct BillieHoverButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BillieHoverButtonBody(configuration: configuration)
    }
}

private struct BillieHoverButtonBody: View {
    let configuration: ButtonStyle.Configuration
    @State private var isHovered = false
    
    var body: some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(isHovered || configuration.isPressed ? Color.compound.bgSubtleSecondary : .clear))
            .onHover { isHovered = $0 }
    }
}
