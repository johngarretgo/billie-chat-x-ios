//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation
import MatrixRustSDK
import MatrixRustSDKMocks

/// Made-up chats for App Store screenshots (`UI_TESTS_SCREEN=billieScreenshots`). No real people or messages.
enum BillieScreenshotFixtures {
    static let featuredRoomID = "finance"

    /// A stock room icon served by `MediaProviderMock` (`mxc://billie-icon/<file>`).
    static func iconURL(_ file: String) -> URL {
        URL(string: "mxc://billie-icon/\(file)")!
    }

    static var rooms: [RoomSummary] {
        let now = Date()
        return [
            room("finance", "Finance", icon: "finance", "Maria: Month-end close is on track, reports by Friday", now.addingTimeInterval(-120), unread: 3),
            room("announcements", "Announcements", icon: "announcements", "Town hall moves to 3 PM tomorrow", now.addingTimeInterval(-900), unread: 1, mentions: 1),
            room("marketing", "Marketing", icon: "marketing", "You: Campaign assets are in the shared folder", now.addingTimeInterval(-2400)),
            room("ana", "Ana Reyes", icon: nil, "Sounds good, see you at 2!", now.addingTimeInterval(-3600), isDirect: true),
            room("engineering", "Engineering", icon: "engineering", "Release 4.2 is live 🎉", now.addingTimeInterval(-5400)),
            room("support", "Customer Support", icon: "support", "Paolo: Queue is clear for the morning", now.addingTimeInterval(-9000)),
            room("hr", "People & HR", icon: "people-hr", "Holiday schedule is now posted", now.addingTimeInterval(-86400)),
            room("social", "Social", icon: "social", "Who is joining Friday lunch?", now.addingTimeInterval(-90000)),
            room("data", "Data", icon: "data", "Dashboard refresh finished", now.addingTimeInterval(-100_000))
        ]
    }

    static var featuredTimeline: [TimelineItemProxy] {
        let start = Date().addingTimeInterval(-130 * 60)
        let lines: [(String, String, Bool)] = [
            ("Leah Tan", "Good morning! Coffee is on me today ☕", false),
            ("Jun Cruz", "Haha thanks Leah!", false),
            ("Maria Santos", "Reminder: expense reports are due on the 28th.", false),
            ("You", "Noted. I will send mine this afternoon.", true),
            ("Jun Cruz", "Is the new invoice template ready to use?", false),
            ("Leah Tan", "Yes, it is pinned in this room.", false),
            ("Maria Santos", "Perfect. Please use it from today on.", false),
            ("Jun Cruz", "Uploaded the November bank statements to the drive.", false),
            ("Leah Tan", "Vendor payments for this week are scheduled.", false),
            ("Maria Santos", "Thanks both! Let us review the trial balance after lunch.", false),
            ("You", "Sounds good 👌", true),
            ("Maria Santos", "Morning team! Month-end close starts today.", false),
            ("Jun Cruz", "Bank reconciliations are done for all accounts.", false),
            ("You", "Great work. Can we have the draft reports by Friday?", true),
            ("Maria Santos", "Yes, Friday works. I will share the file in a thread.", false),
            ("Leah Tan", "Payables cut-off is 5 PM today, please send any last invoices.", false),
            ("You", "Thanks Leah, noted 👍", true),
            ("Maria Santos", "Month-end close is on track, reports by Friday", false)
        ]
        return lines.enumerated().map { index, line in
            text(line.1, sender: line.0, isOwn: line.2, at: start.addingTimeInterval(Double(index) * 7 * 60))
        }
    }

    private static func room(_ id: String, _ name: String, icon: String?, _ lastMessage: String, _ date: Date,
                             unread: UInt = 0, mentions: UInt = 0, isDirect: Bool = false) -> RoomSummary {
        RoomSummary(room: RoomSDKMock(),
                    id: id,
                    joinRequestType: nil,
                    isJoined: true,
                    name: name,
                    isDirect: isDirect,
                    isSpace: false,
                    avatarURL: icon.map(iconURL) ?? (isDirect ? .mockMXCUserAvatar : nil),
                    heroes: [],
                    activeMembersCount: 12,
                    lastMessage: AttributedString(lastMessage),
                    lastMessageDate: date,
                    lastMessageState: nil,
                    unreadMessagesCount: unread,
                    unreadMentionsCount: mentions,
                    unreadNotificationsCount: unread,
                    notificationMode: .allMessages,
                    canonicalAlias: nil,
                    alternativeAliases: [],
                    hasOngoingCall: false,
                    activeCallIntent: nil,
                    isMarkedUnread: false,
                    isFavourite: false,
                    isTombstoned: false)
    }

    private static func text(_ body: String, sender: String, isOwn: Bool, at date: Date) -> TimelineItemProxy {
        let messageType = MessageType.text(content: .init(body: body, formatted: nil))
        let content = TimelineItemContent.msgLike(content: .init(kind: .message(content: .init(msgType: messageType,
                                                                                               body: body,
                                                                                               isEdited: false,
                                                                                               mentions: nil)),
                                                                 inReplyTo: nil,
                                                                 threadRoot: nil,
                                                                 threadSummary: nil))
        let userID = "@\(sender.lowercased().replacingOccurrences(of: " ", with: ".")):billiechat.example"
        let configuration = EventTimelineItemSDKMockConfiguration(sender: userID,
                                                                  senderProfile: .ready(displayName: sender,
                                                                                        displayNameAmbiguous: false,
                                                                                        avatarUrl: nil,
                                                                                        status: nil,
                                                                                        call: nil),
                                                                  isOwn: isOwn,
                                                                  canBeRepliedTo: true,
                                                                  content: content,
                                                                  timestamp: date)
        return .event(EventTimelineItemProxy(item: EventTimelineItem(configuration: configuration), uniqueID: .init(UUID().uuidString)))
    }
}
