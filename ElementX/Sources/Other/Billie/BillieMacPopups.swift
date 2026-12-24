//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI

/// A round × button that closes a sheet (Billie Chat X for Mac, where sheets can't be swiped away).
struct BillieSheetCloseButton: View {
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            CompoundIcon(\.close, size: .small, relativeTo: .compound.bodyLG)
                .foregroundStyle(.compound.iconSecondary)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.compound.bgSubtleSecondary))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .help(L10n.actionClose)
        .accessibilityLabel(L10n.actionClose)
    }
}

extension View {
    /// Billie Chat X for Mac: a right-click runs `secondary` instead of opening a menu; a click runs `primary`.
    /// Elsewhere the view is unchanged. On the Mac the view's own tap gestures are replaced by `primary`.
    @ViewBuilder
    func billieOnSecondaryClick(primary: (() -> Void)? = nil, _ secondary: @escaping () -> Void) -> some View {
        if ProcessInfo.processInfo.isRunningOnMac {
            overlay(BillieClickView(primary: primary, secondary: secondary))
        } else {
            self
        }
    }
}

private struct BillieClickView: UIViewRepresentable {
    let primary: (() -> Void)?
    let secondary: () -> Void
    
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        // The right-click arrives as a context menu request, which the nearest interaction gets before the message's own menu.
        view.addInteraction(UIContextMenuInteraction(delegate: context.coordinator))
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked))
        view.addGestureRecognizer(tap)
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.primary = primary
        context.coordinator.secondary = secondary
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(primary: primary, secondary: secondary)
    }
    
    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var primary: (() -> Void)?
        var secondary: () -> Void
        
        init(primary: (() -> Void)?, secondary: @escaping () -> Void) {
            self.primary = primary
            self.secondary = secondary
        }
        
        @objc func clicked() {
            primary?()
        }
        
        func contextMenuInteraction(_ interaction: UIContextMenuInteraction,
                                    configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            DispatchQueue.main.async { [secondary] in secondary() }
            return nil
        }
    }
}

// MARK: - Message hover cues (Billie Chat X for Mac, as in Billie Chat)

extension View {
    /// Lifts the view a little while the pointer is over it, so it reads as clickable.
    func billieHoverLift() -> some View {
        modifier(BillieHoverLift())
    }
    
    /// Shows the date and time in a small card soon after the pointer rests on the view.
    func billieTimeTooltip(_ date: Date) -> some View {
        modifier(BillieTimeTooltip(date: date))
    }
}

private struct BillieHoverLift: ViewModifier {
    @State private var isHovered = false
    
    func body(content: Content) -> some View {
        content
            .scaleEffect(isHovered ? 1.06 : 1)
            .offset(y: isHovered ? -2 : 0)
            .shadow(color: .black.opacity(isHovered ? 0.18 : 0), radius: 4, y: 2)
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// A name that underlines while the pointer is over it.
struct BillieHoverUnderlineText: View {
    let text: String
    let font: Font
    let color: Color
    @State private var isHovered = false
    
    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .underline(isHovered, color: color)
            .onHover { isHovered = $0 }
    }
}

private struct BillieTimeTooltip: ViewModifier {
    let date: Date
    @State private var isHovered = false
    @State private var isShowing = false
    
    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                isHovered = hovering
                if hovering {
                    Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        if isHovered { isShowing = true }
                    }
                } else {
                    isShowing = false
                }
            }
            .popover(isPresented: $isShowing, arrowEdge: .bottom) {
                VStack(spacing: 2) {
                    Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                        .font(.compound.bodySMSemibold)
                        .foregroundStyle(.compound.textPrimary)
                    Text(date.formatted(date: .omitted, time: .shortened))
                        .font(.compound.bodySM)
                        .foregroundStyle(.compound.textSecondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .presentationCompactAdaptation(.popover)
            }
            .accessibilityHint(date.formatted(date: .complete, time: .shortened))
    }
}

/// Applies a change only on the Mac.
struct BillieMacOnly<Output: View>: ViewModifier {
    let transform: (AnyView) -> Output
    
    init(_ transform: @escaping (AnyView) -> Output) {
        self.transform = transform
    }
    
    @ViewBuilder
    func body(content: Content) -> some View {
        if ProcessInfo.processInfo.isRunningOnMac {
            transform(AnyView(content))
        } else {
            content
        }
    }
}
