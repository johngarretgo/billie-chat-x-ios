//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// Billie Chat X appearance: message style (bubbles or compact, like Billie Chat's Modern) and text size.
enum BillieAppearance {
    nonisolated static let compactKey = "billie.timelineCompact"
    static let textSizeKey = CompoundTextScale.userDefaultsKey
    /// Compact until the person picks a style in Settings.
    nonisolated static let compactByDefault = true
    
    /// Mac compact layout: the message time is beside the sender's name instead of after the message.
    nonisolated static var macShowsTimeBesideName: Bool {
        guard ProcessInfo.processInfo.isRunningOnMac else { return false }
        return UserDefaults.standard.object(forKey: compactKey) as? Bool ?? compactByDefault
    }

    /// Clears build 16's text size override; the size is now an exact scale applied to every font (`CompoundTextScale`).
    static func applyTextSize(to scene: UIWindowScene) {
        if scene.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
            scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
        }
    }
}

/// Settings rows: Message style and Text size.
struct BillieAppearanceSection: View {
    var body: some View {
        Section {
            BillieAppearanceRows()
        } header: {
            Text("Appearance")
                .compoundListSectionHeader()
        }
    }
}

struct BillieAppearanceRows: View {
    @AppStorage(BillieAppearance.compactKey) private var isCompact = BillieAppearance.compactByDefault

    var body: some View {
        Group {
            ListRow(label: .default(title: "Message style", icon: \.chat),
                    kind: .picker(selection: $isCompact, items: [(title: "Bubbles", tag: false), (title: "Compact", tag: true)]))
            ListRow(label: .default(title: "Text size", icon: \.textFormatting),
                    kind: .picker(selection: textSizeBinding, items: CompoundTextScale.percentages.map { (title: "\($0)%", tag: $0) }))
        }
    }

    private var textSizeBinding: Binding<Int> {
        Binding {
            CompoundTextScaleObserver.shared.percentage
        } set: { newValue in
            CompoundTextScaleObserver.shared.set(newValue)
            // Message text is laid out ahead of time and cached; drop the cache so it uses the new size.
            AttributedStringBuilder.invalidateCaches()
        }
    }
}
