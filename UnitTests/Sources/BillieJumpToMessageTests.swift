//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

@testable import ElementX
import SwiftUI
import Testing

/// Opening a message from Bookmarks, Mentions, search or a link must land on that message the first time.
@MainActor
@Suite(.serialized)
struct BillieJumpToMessageTests {
    private static let targetID = "$60"
    
    private struct Screen {
        let window: UIWindow
        let controller: TimelineControllerMock
        let viewModel: TimelineViewModel
        
        var tableView: UITableView? { Self.find(in: window) }
        
        private static func find(in view: UIView) -> UITableView? {
            (view as? UITableView) ?? view.subviews.lazy.compactMap { find(in: $0) }.first
        }
        
        var showsTarget: Bool {
            guard let tableView else { return false }
            return tableView.visibleCells.contains { cell in
                guard (cell as? TimelineItemCell)?.item?.identifier.eventID == targetID else { return false }
                let shown = cell.frame.intersection(tableView.bounds)
                return shown.height >= min(cell.frame.height, 40)
            }
        }
    }
    
    private func message(_ index: Int, isLong: Bool? = nil, text: String? = nil) -> RoomTimelineItemProtocol {
        let isLong = isLong ?? (index % 3 == 0)
        return TextRoomTimelineItem(id: .event(uniqueID: .init("u\(index)"), eventOrTransactionID: .eventID("$\(index)")),
                                    timestamp: Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 4000),
                                    isOutgoing: index % 4 == 0,
                                    isEditable: false,
                                    canBeRepliedTo: true,
                                    sender: .init(id: "@\(index % 5):x.com", displayName: "Person \(index % 5)"),
                                    content: .init(body: text ?? (isLong ? String(repeating: "A long message number \(index). ", count: 25) : "Message \(index)")))
    }
    
    private func open(items: [RoomTimelineItemProtocol], isLive: Bool = false, isPushed: Bool = false) -> Screen {
        let controller = TimelineControllerMock(.init(timelineKind: isLive ? .live : .detached, timelineItems: items))
        let viewModel = TimelineViewModel(roomProxy: JoinedRoomProxyMock(.init(name: "")),
                                          focussedEventID: Self.targetID,
                                          timelineController: controller,
                                          userSession: UserSessionMock(.init()),
                                          mediaPlayerProvider: MediaPlayerProviderMock(),
                                          userIndicatorController: UserIndicatorControllerMock(),
                                          appMediator: AppMediatorMock(.init()),
                                          analyticsService: AnalyticsServiceMock(.init()),
                                          emojiProvider: EmojiProvider(userSettings: .mock()),
                                          linkMetadataProvider: LinkMetadataProvider(userSession: UserSessionMock(.init())),
                                          timelineControllerFactory: TimelineControllerFactoryMock(.init()))
        controller.callbacks.send(.isLive(isLive))
        let window = UIWindow(frame: .init(x: 0, y: 0, width: 400, height: 700))
        window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let timeline = UIHostingController(rootView: TimelineView(timelineContext: viewModel.context))
        if isPushed {
            let navigationController = UINavigationController(rootViewController: UIViewController())
            window.rootViewController = navigationController
            window.makeKeyAndVisible()
            navigationController.pushViewController(timeline, animated: true)
        } else {
            window.rootViewController = timeline
            window.makeKeyAndVisible()
        }
        return Screen(window: window, controller: controller, viewModel: viewModel)
    }
    
    private func update(_ screen: Screen, items: [RoomTimelineItemProtocol], isSwitching: Bool = false) {
        screen.controller.timelineItems = items
        screen.controller.callbacks.send(.updatedTimelineItems(timelineItems: items, isSwitchingTimelines: isSwitching))
    }
    
    @Test
    func landsWhenMessagesAreAlreadyLoaded() async throws {
        let screen = open(items: (0..<100).map { message($0) })
        try await Task.sleep(for: .seconds(1.5))
        #expect(screen.showsTarget)
    }
    
    @Test(arguments: [0, 50, 400])
    func landsWhenMessagesLoadLater(milliseconds: Int) async throws {
        let screen = open(items: [])
        try await Task.sleep(for: .milliseconds(milliseconds))
        update(screen, items: (0..<100).map { message($0) }, isSwitching: true)
        try await Task.sleep(for: .seconds(1.5))
        #expect(screen.showsTarget)
    }
    
    @Test
    func staysWhenMessagesAroundItGrow() async throws {
        let screen = open(items: (0..<100).map { message($0, isLong: false) })
        try await Task.sleep(for: .seconds(0.5))
        // Decrypted text, pictures and link previews arrive after the jump and make rows taller.
        update(screen, items: (0..<100).map { message($0, isLong: $0 != 60) })
        try await Task.sleep(for: .seconds(1))
        #expect(screen.showsTarget)
    }
    
    @Test
    func staysWhenNewerAndOlderMessagesLoad() async throws {
        let screen = open(items: (40..<70).map { message($0) })
        try await Task.sleep(for: .seconds(0.4))
        update(screen, items: (40..<100).map { message($0) })
        try await Task.sleep(for: .seconds(0.4))
        update(screen, items: (0..<130).map { message($0) })
        try await Task.sleep(for: .seconds(1))
        #expect(screen.showsTarget)
    }
    
    /// The chat already had the message, then its first sync brings newer ones.
    @Test(arguments: [0, 100, 600])
    func staysWhenLiveChatCatchesUp(milliseconds: Int) async throws {
        let screen = open(items: (40..<70).map { message($0) }, isLive: true)
        try await Task.sleep(for: .milliseconds(milliseconds))
        update(screen, items: (40..<110).map { message($0) })
        try await Task.sleep(for: .seconds(1.5))
        #expect(screen.showsTarget)
    }
    
    @Test
    func staysWhenTheWindowChangesSize() async throws {
        let screen = open(items: (0..<100).map { message($0) })
        try await Task.sleep(for: .seconds(0.3))
        screen.window.frame.size = CGSize(width: 900, height: 500)
        try await Task.sleep(for: .seconds(1))
        #expect(screen.showsTarget)
    }
    
    /// The live chat had the message, or failed to load it, and then shows other messages: load the ones around it.
    @Test(arguments: [true, false])
    func jumpsAgainWhenTheLiveChatLosesTheMessage(hadIt: Bool) async throws {
        let screen = open(items: hadIt ? (40..<70).map { message($0) } : [], isLive: true)
        screen.controller.focusOnEventTimelineSizeClosure = { [controller = screen.controller] _, _ in
            controller.callbacks.send(.isLive(false))
            let items = (0..<100).map { message($0) }
            controller.timelineItems = items
            controller.callbacks.send(.updatedTimelineItems(timelineItems: items, isSwitchingTimelines: true))
            return .success(())
        }
        try await Task.sleep(for: .seconds(0.4))
        update(screen, items: (200..<220).map { message($0) })
        try await Task.sleep(for: .seconds(1.5))
        #expect(screen.showsTarget)
        #expect(screen.controller.focusOnEventTimelineSizeCallsCount == 1)
    }
    
    /// Tall messages around the one jumped to and short ones after it, in a chat pushed over another: laying the page out
    /// again changes the guessed heights of all the rows in between.
    @Test(arguments: [0, 30, 100, 300])
    func staysWhenThePageIsLaidOutAgain(milliseconds: Int) async throws {
        func items(_ range: Range<Int>) -> [RoomTimelineItemProtocol] {
            range.map { message($0, text: $0 <= 60 && $0 != 60 ? String(repeating: "A tall message. ", count: 90) : "Call \($0)") }
        }
        let screen = open(items: [], isPushed: true)
        update(screen, items: items(20..<200), isSwitching: true)
        try await Task.sleep(for: .milliseconds(milliseconds))
        screen.window.frame.size = CGSize(width: 700, height: 760)
        try await Task.sleep(for: .milliseconds(100))
        screen.window.frame.size = CGSize(width: 820, height: 640)
        try await Task.sleep(for: .seconds(1.2))
        #expect(screen.showsTarget)
    }
    
    @Test
    func doesNotHoldAgainstTheUser() async throws {
        let screen = open(items: (0..<100).map { message($0) })
        try await Task.sleep(for: .seconds(0.5))
        let tableView = try #require(screen.tableView)
        tableView.delegate?.scrollViewWillBeginDragging?(tableView)
        tableView.contentOffset.y = 200
        try await Task.sleep(for: .seconds(0.5))
        #expect(!screen.showsTarget)
    }
}
