//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

/// Finds images, videos and files for the Has filter, which the on-device text index doesn't cover.
///
/// Each chat in scope gets a media-only timeline that is paged back on demand, so
/// "Search further back" can reach older media without starting over.
final class SearchScreenMediaSearch {
    /// Chats searched when the In filter isn't set: the most recently active ones.
    static let defaultRoomLimit = 25

    private let clientProxy: ClientProxyProtocol
    private let searchService: SearchServiceProxyProtocol
    private let messageTypes: [TimelineAllowedMessageType]
    private var timelines: [(roomID: String, timeline: TimelineProxyProtocol)] = []
    private(set) var roomCount = 0

    init(clientProxy: ClientProxyProtocol, searchService: SearchServiceProxyProtocol, messageTypes: [TimelineAllowedMessageType]) {
        self.clientProxy = clientProxy
        self.searchService = searchService
        self.messageTypes = messageTypes
    }

    /// Whether any chat still has older media to load.
    var canLoadMore: Bool {
        timelines.contains { $0.timeline.timelineItemProvider.paginationState.backward != .endReached }
    }

    /// Opens a media timeline for each chat and loads its first page.
    func start(roomIDs: [String]) async {
        roomCount = roomIDs.count
        for roomID in roomIDs {
            guard !Task.isCancelled else { return }
            guard case .joined(let room) = await clientProxy.roomForIdentifier(roomID) else { continue }
            guard case .success(let timeline) = await room.messageFilteredTimeline(focus: .live,
                                                                                  allowedMessageTypes: messageTypes,
                                                                                  presentation: .mediaFilesScreen) else {
                continue
            }
            timelines.append((roomID, timeline))
        }
        await loadMore()
    }

    /// Pages every chat's media timeline further back.
    func loadMore() async {
        await withTaskGroup(of: Void.self) { group in
            for entry in timelines where entry.timeline.timelineItemProvider.paginationState.backward != .endReached {
                group.addTask {
                    _ = await entry.timeline.paginateBackwards(requestSize: 100)
                }
            }
        }
    }

    /// The media loaded so far that matches the keyword and filters, newest first.
    func results(term: String, filters: SearchScreenFilters, calendar: Calendar = .current) -> [SearchServiceResult] {
        let words = SearchScreenQueryBuilder.words(in: term)
        var results = [SearchServiceResult]()
        for (roomID, timeline) in timelines {
            for item in timeline.timelineItemProvider.itemProxies {
                guard case .event(let eventItem) = item,
                      let result = searchService.makeResult(roomID: roomID, eventItem: eventItem),
                      Self.matches(result, words: words, filters: filters, calendar: calendar) else {
                    continue
                }
                results.append(result)
            }
        }
        return results.sorted { $0.timestamp > $1.timestamp }
    }

    // MARK: - Private

    private static func matches(_ result: SearchServiceResult, words: [String], filters: SearchScreenFilters, calendar: Calendar) -> Bool {
        if !filters.senders.isEmpty, !filters.senders.contains(result.sender.id) {
            return false
        }
        guard case .message(let message) = result.content else { return false }
        let text: String
        switch message {
        case .image(let content):
            guard filters.has.contains(.image) else { return false }
            text = [content.filename, content.caption ?? ""].joined(separator: "\n")
        case .video(let content):
            guard filters.has.contains(.video) else { return false }
            text = [content.filename, content.caption ?? ""].joined(separator: "\n")
        case .file(let content):
            guard filters.has.contains(.file) else { return false }
            text = [content.filename, content.caption ?? ""].joined(separator: "\n")
        case .audio(let content):
            guard filters.has.contains(.file) else { return false }
            text = [content.filename, content.caption ?? ""].joined(separator: "\n")
        case .gallery(let content):
            guard filters.has.contains(.image) || filters.has.contains(.video) else { return false }
            text = content.body
        default:
            return false
        }
        let lowered = text.lowercased()
        guard words.allSatisfy({ lowered.contains($0) }) else { return false }
        return matchesDates(result.timestamp, dates: filters.dates, calendar: calendar)
    }

    static func matchesDates(_ timestamp: Date, dates: [SearchScreenDateFilter], calendar: Calendar) -> Bool {
        let ons = dates.filter { $0.dateOperator == .on }
        for date in dates {
            let start = calendar.startOfDay(for: date.day)
            let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            switch date.dateOperator {
            case .before where timestamp >= start: return false
            case .after where timestamp < next: return false
            default: break
            }
        }
        guard !ons.isEmpty else { return true }
        return ons.contains { date in
            let start = calendar.startOfDay(for: date.day)
            let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            return timestamp >= start && timestamp < next
        }
    }
}
