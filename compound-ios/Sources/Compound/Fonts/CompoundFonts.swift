//
// Copyright 2025 Element Creations Ltd.
// Copyright 2023-2025 New Vector Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

import SwiftUI

public extension Font {
    /// The fonts used by Element as defined in Compound Design Tokens.
    static let compound = CompoundFonts()
}

/// A manual mapping of the Compound font styles to iOS styles. This will be
/// generated directly from the style dictionary in the future.
public struct CompoundFonts {
    public var bodyXS: Font { .compoundScaled(.caption1) }
    public var bodyXSSemibold: Font { .compoundScaled(.caption1).weight(.semibold) }
    public var bodySM: Font { .compoundScaled(.footnote) }
    public var bodySMSemibold: Font { .compoundScaled(.footnote).weight(.semibold) }
    public var bodyMD: Font { .compoundScaled(.subheadline) }
    public var bodyMDSemibold: Font { .compoundScaled(.subheadline).weight(.semibold) }
    public var bodyLG: Font { .compoundScaled(.body) }
    public var bodyLGSemibold: Font { .compoundScaled(.body).weight(.semibold) }
    public var headingSM: Font { .compoundScaled(.title3) }
    public var headingSMSemibold: Font { .compoundScaled(.title3).weight(.semibold) }
    public var headingMD: Font { .compoundScaled(.title2) }
    public var headingMDBold: Font { .compoundScaled(.title2).bold() }
    public var headingLG: Font { .compoundScaled(.title1) }
    public var headingLGBold: Font { .compoundScaled(.title1).bold() }
    public var headingXL: Font { .compoundScaled(.largeTitle) }
    public var headingXLBold: Font { .compoundScaled(.largeTitle).bold() }
}

/// Billie Chat X: the app-wide text size, a percentage of the iPhone's own size.
public nonisolated enum CompoundTextScale {
    public static let userDefaultsKey = "billie.textSizePercent"
    public static let percentages = [90, 95, 100, 105, 110]
    public static let defaultPercentage = 95
    
    public static var factor: CGFloat {
        CGFloat(storedPercentage) / 100
    }
    
    public static var storedPercentage: Int {
        let stored = UserDefaults.standard.integer(forKey: userDefaultsKey)
        return percentages.contains(stored) ? stored : defaultPercentage
    }
}

/// Billie Chat X: lets views redraw when the text size changes. Every Compound font reads it, so each view
/// using one tracks it through Observation.
@Observable
public final class CompoundTextScaleObserver {
    public static let shared = CompoundTextScaleObserver()
    public var percentage = CompoundTextScale.storedPercentage
    
    /// Saves a new text size and redraws everything that uses a Compound font.
    public func set(_ percentage: Int) {
        UserDefaults.standard.set(percentage, forKey: CompoundTextScale.userDefaultsKey)
        self.percentage = percentage
    }
}

public extension Font {
    /// The system text style scaled by the Billie Chat X text size.
    static func compoundScaled(_ style: UIFont.TextStyle) -> Font {
        let factor = CGFloat(CompoundTextScaleObserver.shared.percentage) / 100
        let font = UIFont.preferredFont(forTextStyle: style)
        return factor == 1 ? Font(font) : Font(font.withSize((font.pointSize * factor).rounded()))
    }
}

public extension UIFont {
    /// The preferred font for a text style, scaled by the Billie Chat X text size.
    nonisolated static func compoundScaled(forTextStyle style: UIFont.TextStyle) -> UIFont {
        let font = UIFont.preferredFont(forTextStyle: style)
        return CompoundTextScale.factor == 1 ? font : font.withSize((font.pointSize * CompoundTextScale.factor).rounded())
    }
}

public extension Font.TextStyle {
    /// The text styles used by Element as defined in Compound Design Tokens.
    static let compound = CompoundTextStyles()
}

/// A manual mapping of the Compound font styles to iOS text styles. This is useful
/// for `@ScaledMetric` along with modifiers such as `scaledPadding` etc.
public struct CompoundTextStyles {
    public let bodyXS = Font.TextStyle.caption
    public let bodySM = Font.TextStyle.footnote
    public let bodyMD = Font.TextStyle.subheadline
    public let bodyLG = Font.TextStyle.body
    public let headingSM = Font.TextStyle.title3
    public let headingMD = Font.TextStyle.title2
    public let headingLG = Font.TextStyle.title
    public let headingXL = Font.TextStyle.largeTitle
}
