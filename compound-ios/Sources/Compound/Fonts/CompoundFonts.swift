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

/// Billie Chat X: the app-wide text size. 100% is 95% of the iPhone's own size; the others step 5% from there.
public nonisolated enum CompoundTextScale {
    public static let userDefaultsKey = "billie.textSize.v2"
    public static let percentages = [90, 95, 100, 105, 110]
    public static let defaultPercentage = 100
    /// The share of the iPhone's own size that 100% stands for.
    /// Billie Chat X: 20% larger on the Mac (user's request).
    public static let base: CGFloat = ProcessInfo.processInfo.isMacCatalystApp ? 0.95 * 1.2 : 0.95
    
    public static var factor: CGFloat {
        factor(for: storedPercentage)
    }
    
    public static var storedPercentage: Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: userDefaultsKey) == nil, let migrated = migratedPercentage(defaults) {
            defaults.set(migrated, forKey: userDefaultsKey)
        }
        let stored = defaults.integer(forKey: userDefaultsKey)
        return percentages.contains(stored) ? stored : defaultPercentage
    }
    
    public static func factor(for percentage: Int) -> CGFloat {
        CGFloat(percentage) / 100 * base
    }
    
    // Builds 19–31 saved a share of the system size under the old key (95 meant today's 100%).
    private static func migratedPercentage(_ defaults: UserDefaults) -> Int? {
        let old = defaults.integer(forKey: "billie.textSizePercent")
        guard old > 0 else { return nil }
        let label = Int((CGFloat(old) / base / 5).rounded()) * 5
        return min(max(label, percentages.first ?? label), percentages.last ?? label)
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
        let factor = CompoundTextScale.factor(for: CompoundTextScaleObserver.shared.percentage)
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
