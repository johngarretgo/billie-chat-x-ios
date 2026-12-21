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
    static let textSizeKey = "billie.textSizePercent"
    static let didChangeTextSize = Notification.Name("billieDidChangeTextSize")

    /// The sizes offered. iOS text sizes come in steps, so each maps to the nearest one.
    static let textSizes = [85, 90, 100, 110, 115]

    static var textSizePercent: Int {
        let stored = UserDefaults.standard.integer(forKey: textSizeKey)
        return textSizes.contains(stored) ? stored : 100
    }

    /// The text size to force, or nil at 100% to follow the iPhone's own setting.
    static func contentSizeCategory(for percent: Int) -> UIContentSizeCategory? {
        switch percent {
        case 85: .extraSmall // 14pt body, 82%
        case 90: .small // 15pt, 88%
        case 110: .extraLarge // 19pt, 112%
        case 115: .extraExtraLarge // 21pt, 124%
        default: nil // 17pt
        }
    }

    /// Applies the saved text size to the whole scene.
    static func applyTextSize(to scene: UIWindowScene) {
        if let category = contentSizeCategory(for: textSizePercent) {
            scene.traitOverrides.preferredContentSizeCategory = category
        } else if scene.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
            scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
        }
    }
}

/// Settings rows: Message style and Text size.
struct BillieAppearanceSection: View {
    @AppStorage(BillieAppearance.compactKey) private var isCompact = false
    @AppStorage(BillieAppearance.textSizeKey) private var textSize = 100

    var body: some View {
        Section {
            ListRow(label: .default(title: "Message style", icon: \.chat),
                    kind: .picker(selection: $isCompact, items: [(title: "Bubbles", tag: false), (title: "Compact", tag: true)]))
            ListRow(label: .default(title: "Text size", icon: \.textFormatting),
                    kind: .picker(selection: textSizeBinding, items: BillieAppearance.textSizes.map { (title: "\($0)%", tag: $0) }))
        } header: {
            Text("Appearance")
                .compoundListSectionHeader()
        }
    }

    private var textSizeBinding: Binding<Int> {
        Binding {
            BillieAppearance.textSizes.contains(textSize) ? textSize : 100
        } set: { newValue in
            textSize = newValue
            NotificationCenter.default.post(name: BillieAppearance.didChangeTextSize, object: nil)
        }
    }
}
