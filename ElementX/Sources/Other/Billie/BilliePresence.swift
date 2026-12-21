//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Foundation
import MatrixRustSDK

extension BilliePresence {
    var rustValue: PresenceState {
        switch self {
        case .online: .online
        case .busy: .unavailable
        case .offline: .offline
        }
    }
}
