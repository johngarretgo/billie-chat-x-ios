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

/// The settings row where the user picks their presence: one pill per choice.
struct BilliePresenceRow: View {
    @Binding var selection: BilliePresence
    
    var body: some View {
        ListRow(kind: .custom {
            VStack(alignment: .leading, spacing: 0) {
                ListRowLabel.default(title: "Presence", icon: \.userProfile)
                    .accessibilityAddTraits(.isHeader)
                
                // Side by side, or stacked when the text is too large for that.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { pills }
                    VStack(spacing: 8) { pills }
                }
                .padding(.horizontal, ListRowPadding.horizontal)
                .padding(.bottom, 12)
            }
        })
    }
    
    private var pills: some View {
        ForEach(BilliePresence.allCases, id: \.self) { option in
            let isSelected = option == selection
            
            Button { selection = option } label: {
                HStack(spacing: 6) {
                    BilliePresenceDot(presence: option, size: 10)
                    Text(option.title)
                        .font(isSelected ? .compound.bodyMDSemibold : .compound.bodyMD)
                        .foregroundStyle(isSelected ? .compound.textPrimary : .compound.textSecondary)
                        .fixedSize()
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? Color.compound.bgSubtlePrimary : .clear, in: Capsule())
                .overlay {
                    Capsule().strokeBorder(isSelected ? Color.compound.borderInteractivePrimary : .compound.borderInteractiveSecondary,
                                           lineWidth: isSelected ? 1.5 : 1)
                }
                .contentShape(Capsule())
            }
            .buttonStyle(.plain) // Otherwise a tap anywhere in the row presses every pill.
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}
