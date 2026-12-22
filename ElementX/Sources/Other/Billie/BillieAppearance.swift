//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X appearance: message style (bubbles or compact, like Billie Chat's Modern) and text size.
enum BillieAppearance {
    static let compactKey = "billie.timelineCompact"
    static let textSizeKey = CompoundTextScale.userDefaultsKey

    /// Clears build 16's text size override; the size is now an exact scale applied to every font (`CompoundTextScale`).
    static func applyTextSize(to scene: UIWindowScene) {
        if scene.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
            scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
        }
    }
}

/// Settings rows: Message style and Text size.
struct BillieAppearanceSection: View {
    @AppStorage(BillieAppearance.compactKey) private var isCompact = false
    @AppStorage(BillieAppearance.textSizeKey) private var textSize = CompoundTextScale.defaultPercentage

    var body: some View {
        Section {
            ListRow(label: .default(title: "Message style", icon: \.chat),
                    kind: .picker(selection: $isCompact, items: [(title: "Bubbles", tag: false), (title: "Compact", tag: true)]))
            ListRow(label: .default(title: "Text size", icon: \.textFormatting),
                    kind: .picker(selection: textSizeBinding, items: CompoundTextScale.percentages.map { (title: "\($0)%", tag: $0) }))
        } header: {
            Text("Appearance")
                .compoundListSectionHeader()
        } footer: {
            if textSizeBinding.wrappedValue != Int((CompoundTextScale.factor * 100).rounded()) {
                Text("The new size applies after you swipe Billie Chat X away and open it again.")
                    .compoundListSectionFooter()
            }
        }
    }

    private var textSizeBinding: Binding<Int> {
        Binding {
            CompoundTextScale.percentages.contains(textSize) ? textSize : CompoundTextScale.defaultPercentage
        } set: { newValue in
            textSize = newValue
        }
    }
}
