//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import SwiftUI
#if targetEnvironment(macCatalyst)
import AppKit
#endif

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

/// The card floats in the window and ignores the pointer. A popover took over the pointer while open,
/// so leaving the time was never noticed and the card stayed.
private struct BillieTimeTooltip: ViewModifier {
    private static let delay = Duration.milliseconds(250)
    private static let duration = Duration.seconds(2)
    
    let date: Date
    @State private var anchor = BillieTooltipAnchorView()
    @State private var showTask: Task<Void, Never>?
    
    func body(content: Content) -> some View {
        content
            .background(BillieTooltipAnchor(view: anchor))
            .onHover { hovering in
                showTask?.cancel()
                guard hovering else {
                    anchor.hide()
                    return
                }
                showTask = Task {
                    try? await Task.sleep(for: Self.delay)
                    guard !Task.isCancelled else { return }
                    anchor.show(BillieTimeCard(date: date))
                    try? await Task.sleep(for: Self.duration)
                    guard !Task.isCancelled else { return }
                    anchor.hide()
                }
            }
            // Set on every move, as the system puts the arrow back.
            .onContinuousHover { phase in
                #if targetEnvironment(macCatalyst)
                switch phase {
                case .active: NSCursor.iBeam.set()
                case .ended: NSCursor.arrow.set()
                }
                #endif
            }
            .onDisappear {
                showTask?.cancel()
                anchor.hide()
            }
            .accessibilityHint(date.formatted(date: .complete, time: .shortened))
    }
}

private struct BillieTimeCard: View {
    let date: Date
    
    var body: some View {
        VStack(spacing: 2) {
            Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                .font(.compound.bodySMSemibold)
                .foregroundStyle(.compound.textPrimary)
            Text(date.formatted(date: .omitted, time: .shortened))
                .font(.compound.bodySM)
                .foregroundStyle(.compound.textSecondary)
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.compound.bgCanvasDefault))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.compound.borderInteractiveSecondary, lineWidth: 1))
        .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        .padding(8) // Room for the shadow.
    }
}

private struct BillieTooltipAnchor: UIViewRepresentable {
    let view: BillieTooltipAnchorView
    
    func makeUIView(context: Context) -> BillieTooltipAnchorView { view }
    func updateUIView(_ uiView: BillieTooltipAnchorView, context: Context) { }
}

/// Marks where the time is, and shows the card above it in the window (below when there's no room).
private final class BillieTooltipAnchorView: UIView {
    /// Only one card at a time, whichever message it belongs to.
    private static var current: UIView?
    private var card: UIView?
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
    }
    
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { hide() }
    }
    
    func show(_ content: some View) {
        guard let window else { return }
        Self.current?.removeFromSuperview()
        
        let card: UIView = UIHostingConfiguration { content }.margins(.all, 0).makeContentView()
        card.isUserInteractionEnabled = false
        card.backgroundColor = .clear
        let size = card.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let anchor = convert(bounds, to: window)
        let x = min(max(anchor.midX - size.width / 2, 0), max(window.bounds.width - size.width, 0))
        let above = anchor.minY - size.height
        let y = above >= window.safeAreaInsets.top ? above : anchor.maxY
        card.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
        card.alpha = 0
        window.addSubview(card)
        UIView.animate(withDuration: 0.12) { card.alpha = 1 }
        self.card = card
        Self.current = card
    }
    
    func hide() {
        guard let card else { return }
        self.card = nil
        UIView.animate(withDuration: 0.12) { card.alpha = 0 } completion: { _ in card.removeFromSuperview() }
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
