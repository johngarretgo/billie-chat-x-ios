//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// Lets Billie screens (Inbox, lobby, active threads) open a chat or thread; the user session flow handles it.
enum BillieRouter {
    static func open(_ route: AppRoute) {
        NotificationCenter.default.post(name: .billieOpenRoute, object: nil, userInfo: ["route": route])
    }

    static func route(from notification: Notification) -> AppRoute? {
        notification.userInfo?["route"] as? AppRoute
    }
}

extension Notification.Name {
    static let billieOpenRoute = Notification.Name("billieOpenRoute")
}
