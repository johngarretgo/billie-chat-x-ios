//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import HTMLParser
import SwiftUI

/// Billie Chat X: layout adjustments for the Mac, where the user asked for roomier lists and messages.
nonisolated enum BillieMacLayout {
    static let isMac = ProcessInfo.processInfo.isRunningOnMac
    /// Sender avatar beside a group of messages on the Mac (Billie Chat's size).
    static let messageAvatarSize: CGFloat = 40
    /// Toolbar, header and rail icons on the Mac (drawn at 77%, so about Billie Chat's 21 pt on screen).
    static let toolbarIconSize: CGFloat = 28
    /// Extra space between lines of a message, as a fraction of the line height (10% on the Mac).
    static let extraLineSpacing: CGFloat = ProcessInfo.processInfo.isRunningOnMac ? 0.1 : 0
    
    /// The given spacing, 10% larger on the Mac.
    static func spacing(_ value: CGFloat) -> CGFloat {
        ProcessInfo.processInfo.isRunningOnMac ? value * 1.1 : value
    }
    
    /// Gives the formatting composer the plain composer's font size. The rich text package uses the system
    /// body font (13 pt on the Mac) where the plain composer follows the app's text size.
    @MainActor
    static func matchRichTextComposerFont() {
        let system = UIFont.preferredFont(forTextStyle: .body).pointSize
        WysiwygFont.scale = UIFont.compoundScaled(forTextStyle: .body).pointSize / system
    }
}
