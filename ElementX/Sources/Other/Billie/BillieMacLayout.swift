//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation

/// Billie Chat X: layout adjustments for the Mac, where the user asked for roomier lists and messages.
nonisolated enum BillieMacLayout {
    /// Extra space between lines of a message, as a fraction of the line height (10% on the Mac).
    static let extraLineSpacing: CGFloat = ProcessInfo.processInfo.isRunningOnMac ? 0.1 : 0
    
    /// The given spacing, 10% larger on the Mac.
    static func spacing(_ value: CGFloat) -> CGFloat {
        ProcessInfo.processInfo.isRunningOnMac ? value * 1.1 : value
    }
}
