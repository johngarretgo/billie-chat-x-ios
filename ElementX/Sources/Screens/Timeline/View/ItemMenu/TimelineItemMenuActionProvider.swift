//
// Copyright 2025 Element Creations Ltd.
// Copyright 2024-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

struct TimelineItemMenuActionProvider {
    let timelineItem: RoomTimelineItemProtocol
    let canCurrentUserSendMessage: Bool
    let canCurrentUserRedactSelf: Bool
    let canCurrentUserRedactOthers: Bool
    let canCurrentUserPin: Bool
    let pinnedEventIDs: Set<String>
    let isViewSourceEnabled: Bool
    let areThreadsEnabled: Bool
    let timelineKind: TimelineKind
    let emojiProvider: EmojiProviderProtocol
    
    // swiftlint:disable:next cyclomatic_complexity
    func makeActions() -> TimelineItemMenuActions? {
        guard let item = timelineItem as? EventBasedTimelineItemProtocol else {
            // Don't show a context menu for non-event based items.
            return nil
        }
        
        if timelineItem is StateRoomTimelineItem {
            // Don't show a context menu for state events.
            return nil
        }
        
        if timelineItem is EncryptedRoomTimelineItem {
            return makeEncryptedItemActions()
        }
        
        var actions: [TimelineItemMenuAction] = []
        var secondaryActions: [TimelineItemMenuAction] = []
        
        if timelineKind == .pinned || timelineKind == .media(.mediaFilesScreen) || timelineKind == .media(.pinnedEventsScreen) {
            actions.append(.viewInRoomTimeline)
        }
        
        if canRedactItem(item), let poll = item.pollIfAvailable, !poll.hasEnded, let eventID = item.id.eventID {
            actions.append(.endPoll(pollStartID: eventID))
        }
        
        if item.canBeRepliedTo, canCurrentUserSendMessage {
            if let messageItem = item as? EventBasedMessageTimelineItemProtocol {
                actions.append(.reply(isThread: messageItem.properties.isThreaded))
            } else {
                actions.append(.reply(isThread: false))
            }
            
            // Billie Chat X: on a message that's already in a thread, the reply above goes to that thread
            // and has the same name. Tapping the thread's name on the message opens the thread.
            if areThreadsEnabled, !timelineKind.isThread, !actions.contains(.reply(isThread: true)) {
                actions.append(.replyInThread)
            }
        }
        
        if item.isForwardable {
            actions.append(.forward(itemID: item.id))
        }
        
        if item.isEditable, canCurrentUserSendMessage {
            if item.supportsMediaCaption {
                if item.hasMediaCaption {
                    actions.append(.editCaption)
                } else {
                    actions.append(.addCaption)
                }
            } else if item is PollRoomTimelineItem {
                actions.append(.editPoll)
            } else if !(item is VoiceMessageRoomTimelineItem) {
                actions.append(.edit)
            }
        }
        
        if item.isRemoteMessage {
            actions.append(.copyPermalink)
        }
        
        if canCurrentUserPin, let eventID = item.id.eventID {
            actions.append(pinnedEventIDs.contains(eventID) ? .unpin : .pin)
        }
        
        if item.isRemoteMessage, let eventID = item.id.eventID {
            actions.append(BookmarkStore.shared.isBookmarked(eventID: eventID) ? .removeBookmark : .bookmark)
            if timelineKind == .live || timelineKind == .detached || timelineKind.isThread {
                actions.append(.markUnreadHere)
            }
        }
        
        if item.isRemoteMessage, item.properties.isEdited {
            actions.append(.editHistory)
        }
        
        if item.isRemoteMessage, let sticker = item as? StickerRoomTimelineItem, !sticker.source.isEncryptedFile {
            actions.append(.stealSticker)
        }
        
        if item.isRemoteMessage, let image = item as? ImageRoomTimelineItem, !image.content.source.isEncryptedFile,
           image.content.contentType == .gif || image.content.imageInfo.mimeType == "image/gif" || image.content.imageInfo.isAnimated == true {
            actions.append(.favouriteGIF)
        }
        
        if item.isCopyable {
            actions.append(.copy)
            
            if !ProcessInfo.processInfo.isRunningOnMac {
                // As of macOS 26.2, the sheet isn't presented, but it is easy enough
                // to select some text and right click on Mac anyway so hide this one.
                actions.append(.translate)
            }
        } else if item.hasMediaCaption {
            actions.append(.copyCaption)
        }
        
        if item.isEditable, item.hasMediaCaption {
            actions.append(.removeCaption)
        }
        
        if isViewSourceEnabled {
            actions.append(.viewSource)
        }
        
        if !item.isOutgoing {
            secondaryActions.append(.report)
        }
        
        if canRedactItem(item) {
            let isMedia = if case .media = timelineKind {
                true
            } else {
                false
            }
            secondaryActions.append(.redact(isMedia: isMedia))
        }
        
        switch timelineKind {
        case .pinned:
            actions = actions.filter(\.canAppearInPinnedEventsTimeline)
            secondaryActions = secondaryActions.filter(\.canAppearInPinnedEventsTimeline)
        case .media:
            actions.append(.downloadMedia)
            actions = actions.filter(\.canAppearInMediaDetails)
            secondaryActions = secondaryActions.filter(\.canAppearInMediaDetails)
        case .live, .detached, .thread:
            break // viewInRoomTimeline is the only non-room item and was added conditionally.
        }
        
        if item.hasFailedToSend {
            actions = actions.filter(\.canAppearInFailedEcho)
            secondaryActions = secondaryActions.filter(\.canAppearInFailedEcho)
        }
        
        if item.isRedacted {
            actions = actions.filter(\.canAppearInRedacted)
            secondaryActions = secondaryActions.filter(\.canAppearInRedacted)
        }
        
        let isReactable = timelineKind == .live || timelineKind == .detached || timelineKind.isThread ? item.isReactable : false
        
        return .init(isReactable: isReactable, actions: actions, secondaryActions: secondaryActions, emojiProvider: emojiProvider)
    }
    
    private func makeEncryptedItemActions() -> TimelineItemMenuActions? {
        var actions: [TimelineItemMenuAction] = [.copyPermalink]
        
        if isViewSourceEnabled {
            actions.append(.viewSource)
        }
        
        return .init(isReactable: false,
                     actions: actions,
                     secondaryActions: [],
                     emojiProvider: emojiProvider)
    }
    
    private func canRedactItem(_ item: EventBasedTimelineItemProtocol) -> Bool {
        item.isOutgoing ? canCurrentUserRedactSelf : canCurrentUserRedactOthers
    }
}
