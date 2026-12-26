//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// The presence shown on the user's own avatar. Nothing until a session is running.
@Observable
final class BillieShownPresence {
    static let shared = BillieShownPresence()
    
    var presence: BilliePresence?
}

/// Green when online, red when busy, a grey ring when offline.
struct BilliePresenceDot: View {
    let presence: BilliePresence
    let size: CGFloat
    
    var body: some View {
        Group {
            switch presence {
            case .online: Circle().fill(Color(red: 0.13, green: 0.69, blue: 0.36))
            case .busy: Circle().fill(Color(red: 0.88, green: 0.2, blue: 0.2))
            case .offline: Circle().strokeBorder(Color.compound.iconSecondary, lineWidth: size * 0.24)
            }
        }
        .frame(width: size, height: size)
    }
}

extension View {
    /// Adds the user's own presence to the corner of their avatar.
    func billieOwnPresence(dotSize: CGFloat) -> some View {
        overlay(alignment: .bottomTrailing) {
            if let presence = BillieShownPresence.shared.presence {
                BilliePresenceDot(presence: presence, size: dotSize)
                    .padding(2)
                    .background(Color.compound.bgCanvasDefault, in: Circle())
                    .offset(x: 3, y: 3)
                    .accessibilityElement()
                    .accessibilityLabel(presence.title)
            }
        }
    }
}

/// The settings row where the user picks their presence, with its colour next to each choice.
struct BilliePresenceRow: View {
    @Binding var selection: BilliePresence
    
    var body: some View {
        ListRow(kind: .custom {
            HStack(spacing: 0) {
                ListRowLabel.default(title: "Presence", icon: \.userProfile)
                    .accessibilityHidden(true)
                Spacer()
                Menu {
                    Picker("Presence", selection: $selection) {
                        ForEach(BilliePresence.allCases, id: \.self) { option in
                            Label { Text(option.title) } icon: { Image(uiImage: Self.menuIcon(option)) }
                                .tag(option)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        BilliePresenceDot(presence: selection, size: 12)
                        Text(selection.title)
                            .font(.compound.bodyLG)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.compound.bodySM)
                    }
                    .foregroundStyle(.compound.textSecondary)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Presence")
                .accessibilityValue(selection.title)
                .padding(.trailing, ListRowPadding.horizontal)
            }
        })
    }
    
    /// Menus draw their icons in one colour unless the image keeps its own.
    private static func menuIcon(_ presence: BilliePresence) -> UIImage {
        let renderer = ImageRenderer(content: BilliePresenceDot(presence: presence, size: 12))
        renderer.scale = 3
        return (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
    }
}
