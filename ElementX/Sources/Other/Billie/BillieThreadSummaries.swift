//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Combine
import SwiftUI

/// Thread summaries from a room's thread list, for thread roots whose events came without one
/// (older threads on matrix.billease.ph). Display only: nothing is sent or marked read.
@Observable
final class BillieThreadSummaries {
    static let shared = BillieThreadSummaries()
    
    private static let refreshInterval: TimeInterval = 60
    private static let maxPages = 10
    
    private var items: [String: [String: RoomThreadListItem]] = [:]
    @ObservationIgnored private var loadedAt: [String: Date] = [:]
    @ObservationIgnored private var services: [String: RoomThreadListServiceProxyProtocol] = [:]
    @ObservationIgnored private var cancellables: [String: AnyCancellable] = [:]
    
    /// The summary for a thread root, when the room's thread list has it.
    func summary(roomID: String, rootEventID: String) -> TimelineItemThreadSummary? {
        guard let item = items[roomID]?[rootEventID], item.numberOfReplies > 0 else { return nil }
        let latest = item.latestMessageDetails ?? item.rootMessageDetails
        let body = latest.message.map { String($0.characters) } ?? ""
        return .loaded(senderID: latest.sender.id,
                       sender: latest.sender,
                       latestEventContent: .message(.text(.init(body: body))),
                       numberOfReplies: Int(item.numberOfReplies))
    }
    
    /// The first line of a thread's root message, for labelling its replies.
    func rootTitle(roomID: String, rootEventID: String) -> String? {
        items[roomID]?[rootEventID]?.rootMessageDetails.message
            .map { String($0.characters) }?
            .split(whereSeparator: \.isNewline).first.map(String.init)
    }
    
    /// Loads the room's thread list (a few pages), at most once a minute.
    func load(roomID: String) async {
        if let last = loadedAt[roomID], Date.now.timeIntervalSince(last) < Self.refreshInterval { return }
        loadedAt[roomID] = .now
        
        let service: RoomThreadListServiceProxyProtocol
        if let existing = services[roomID] {
            service = existing
        } else {
            guard let roomProxy = await BillieAccount.shared.room(roomID) else { return }
            service = roomProxy.threadListService()
            services[roomID] = service
            cancellables[roomID] = service.itemsPublisher
                .receive(on: DispatchQueue.main)
                .sink { [weak self] list in
                    self?.items[roomID] = Dictionary(list.map { ($0.id, $0) }) { first, _ in first }
                }
        }
        
        for _ in 0..<Self.maxPages {
            if case .idle(endReached: true) = service.paginationStatePublisher.value { break }
            guard case .success = await service.paginate() else { break }
        }
    }
}
