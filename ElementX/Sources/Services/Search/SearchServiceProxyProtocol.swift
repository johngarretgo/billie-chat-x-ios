// Copyright 2025 Element Creations Ltd.
// Copyright 2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.

import Combine
import Foundation
import MatrixRustSDK

enum SearchServiceProxyError: Error {
    case sdkError(Error)
}

// sourcery: AutoMockable
protocol SearchServiceProxyProtocol {
    var resultsPublisher: CurrentValuePublisher<[SearchServiceResult], Never> { get }
    
    var paginationStatePublisher: CurrentValuePublisher<SearchServicePaginationState, Never> { get }
    
    func setQuery(_ query: String) async -> Result<Void, SearchServiceProxyError>
    
    /// Loads the next page of results. No-ops if a page is already loading or the end has been reached.
    func paginate() async
    
    /// Turns a timeline event into a search result, for results found outside the index (e.g. media).
    func makeResult(roomID: String, eventItem: EventTimelineItemProxy) -> SearchServiceResult?
}

struct SearchServiceResult {
    let roomID: String
    let eventID: String
    let sender: TimelineItemSender
    let content: TimelineEventContent
    let timestamp: Date
}

extension SearchServiceResult {
    /// The plain text of a text-like message, for the search filters.
    var textBody: String? {
        guard case .message(let message) = content else { return nil }
        switch message {
        case .text(let content): return content.body
        case .notice(let content): return content.body
        case .emote(let content): return content.body
        default: return nil
        }
    }
    
    /// The HTML of a text-like message, where mentions and links live.
    var formattedBodyHTML: String? {
        guard case .message(let message) = content else { return nil }
        switch message {
        case .text(let content): return content.formattedBodyHTMLString
        case .emote(let content): return content.formattedBodyHTMLString
        default: return nil
        }
    }
    
    var isMedia: Bool {
        guard case .message(let message) = content else { return false }
        switch message {
        case .image, .video, .file, .audio, .gallery: return true
        default: return false
        }
    }
}

enum SearchServicePaginationState: Equatable {
    case idle(endReached: Bool)
    case loading
}

extension SearchServicePaginationState {
    init(sdkState: MatrixRustSDK.SearchServicePaginationState) {
        switch sdkState {
        case .loading:
            self = .loading
        case .idle(let endReached):
            self = .idle(endReached: endReached)
        }
    }
}
