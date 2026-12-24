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
    /// Runs the action on a right-click (secondary click) on the Mac; does nothing elsewhere.
    @ViewBuilder
    func billieOnSecondaryClick(_ action: @escaping () -> Void) -> some View {
        if ProcessInfo.processInfo.isRunningOnMac {
            overlay(BillieSecondaryClickView(action: action))
        } else {
            self
        }
    }
}

private struct BillieSecondaryClickView: UIViewRepresentable {
    let action: () -> Void
    
    func makeUIView(context: Context) -> UIView {
        let view = SecondaryClickOnlyView()
        view.backgroundColor = .clear
        let recognizer = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.clicked))
        recognizer.buttonMaskRequired = .secondary
        view.addGestureRecognizer(recognizer)
        return view
    }
    
    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.action = action
    }
    
    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }
    
    final class Coordinator: NSObject {
        var action: () -> Void
        
        init(action: @escaping () -> Void) {
            self.action = action
        }
        
        @objc func clicked() {
            action()
        }
    }
}

/// Takes part in hit-testing only for right-clicks, so left-clicks and taps reach the view underneath.
private final class SecondaryClickOnlyView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let event, event.buttonMask.contains(.secondary) else { return nil }
        return super.hitTest(point, with: event)
    }
}
