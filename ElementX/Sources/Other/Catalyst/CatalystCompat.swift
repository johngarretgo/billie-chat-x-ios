//
// Copyright 2026 John Go
//
// SPDX-License-Identifier: AGPL-3.0-only
//

import SwiftUI
#if canImport(Translation)
import Translation
#endif

// Mac Catalyst test: iOS-only APIs wrapped so the same call sites compile for both.
extension View {
    @ViewBuilder
    func catalystSafeTranslationPresentation(isPresented: Binding<Bool>, text: String) -> some View {
        #if targetEnvironment(macCatalyst)
        self
        #else
        translationPresentation(isPresented: isPresented, text: text)
        #endif
    }
}
