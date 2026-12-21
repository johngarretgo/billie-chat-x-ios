//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Stacks a photo or video with its caption, wrapping the caption at the media's width so the bubble hugs the media.
struct BillieMediaCaptionLayout: Layout {
    var spacing: CGFloat
    /// Narrow media still leaves the caption room to read.
    var minimumWidth: CGFloat = 200

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let media = subviews.first else { return .zero }
        let mediaSize = media.sizeThatFits(proposal)
        let width = columnWidth(mediaWidth: mediaSize.width, proposal: proposal, hasCaption: subviews.count > 1)
        var height = mediaSize.height
        for caption in subviews.dropFirst() {
            height += spacing + caption.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let media = subviews.first else { return }
        let mediaSize = media.sizeThatFits(proposal)
        media.place(at: bounds.origin, proposal: ProposedViewSize(mediaSize))
        var y = bounds.minY + mediaSize.height
        for caption in subviews.dropFirst() {
            let captionProposal = ProposedViewSize(width: bounds.width, height: nil)
            y += spacing
            caption.place(at: CGPoint(x: bounds.minX, y: y), proposal: captionProposal)
            y += caption.sizeThatFits(captionProposal).height
        }
    }

    private func columnWidth(mediaWidth: CGFloat, proposal: ProposedViewSize, hasCaption: Bool) -> CGFloat {
        guard hasCaption else { return mediaWidth }
        let available = proposal.width ?? .infinity
        return min(max(mediaWidth, minimumWidth), available)
    }
}
