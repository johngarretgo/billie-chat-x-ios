//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import SwiftUI

/// A page that brings its own navigation bar when it's a sheet, and uses the surrounding one inside another screen.
struct BillieEmbeddedPage<Content: View>: View {
    let isEmbedded: Bool
    @ViewBuilder let content: () -> Content
    
    var body: some View {
        if isEmbedded {
            content()
        } else {
            NavigationStack { content() }
        }
    }
}
