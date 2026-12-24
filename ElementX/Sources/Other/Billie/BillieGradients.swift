//
// Copyright 2026 John Go.
//
// SPDX-License-Identifier: AGPL-3.0-only.
//

import Compound
import CompoundDesignTokens
import SwiftUI

/// Billie blue in place of Element's green, in every gradient (user's request).
enum BillieGradients {
    static func apply() {
        let colors = Color.compound
        colors.override(\.gradientSubtleStop1, with: CompoundCoreColorTokens.alphaBlue500)
        colors.override(\.gradientSubtleStop2, with: CompoundCoreColorTokens.alphaBlue400)
        colors.override(\.gradientSubtleStop3, with: CompoundCoreColorTokens.alphaBlue300)
        colors.override(\.gradientSubtleStop4, with: CompoundCoreColorTokens.alphaBlue200)
        colors.override(\.gradientSubtleStop5, with: CompoundCoreColorTokens.alphaBlue100)
        
        colors.override(\.gradientActionStop1, with: color(light: (0.30, 0.62, 0.98), dark: (0.60, 0.80, 1.00)))
        colors.override(\.gradientActionStop2, with: color(light: (0.13, 0.48, 0.93), dark: (0.30, 0.62, 0.98)))
        colors.override(\.gradientActionStop3, with: color(light: (0.04, 0.33, 0.75), dark: (0.09, 0.42, 0.85)))
        colors.override(\.gradientActionStop4, with: color(light: (0.02, 0.22, 0.55), dark: (0.03, 0.26, 0.62)))
    }
    
    private typealias RGB = (red: CGFloat, green: CGFloat, blue: CGFloat)
    
    private static func color(light: RGB, dark: RGB) -> Color {
        let lightColor = UIColor(red: light.red, green: light.green, blue: light.blue, alpha: 1)
        let darkColor = UIColor(red: dark.red, green: dark.green, blue: dark.blue, alpha: 1)
        return Color(UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
    }
}
