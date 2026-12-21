//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import Foundation

nonisolated struct CollapsibleTimelineItem: RoomTimelineItemProtocol, Equatable {
    let id: TimelineItemIdentifier
    let items: [RoomTimelineItemProtocol]
    let itemIDs: [TimelineItemIdentifier]
    /// Billie Chat X: true for a run of deleted messages, shown as "N messages deleted".
    let isDeletedMessages: Bool
    
    init(items: [RoomTimelineItemProtocol], isDeletedMessages: Bool = false) {
        self.items = items
        self.isDeletedMessages = isDeletedMessages
        itemIDs = items.map(\.id)
        
        guard let firstItemID = itemIDs.first else {
            fatalError()
        }
        
        id = firstItemID
    }
    
    // MARK: - Equatable
    
    static func == (lhs: CollapsibleTimelineItem, rhs: CollapsibleTimelineItem) -> Bool {
        // Technically not a correct implementation of equality as the items themselves could be updated.
        lhs.id == rhs.id && lhs.itemIDs == rhs.itemIDs
    }
}
