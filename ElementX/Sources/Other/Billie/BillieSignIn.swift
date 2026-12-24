//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation

/// Billie Chat X: whether the next sign-in page opens in a fresh private window, so the server's page
/// doesn't offer the account it remembers ("Sign in with a different account" on the start screen).
enum BillieSignIn {
    private static var usesFreshWindowNext = false

    static func setUsesFreshWindow(_ fresh: Bool) {
        usesFreshWindowNext = fresh
    }

    /// Reads the choice for this sign-in and resets it.
    static func takeUsesFreshWindow() -> Bool {
        defer { usesFreshWindowNext = false }
        return usesFreshWindowNext
    }
}
