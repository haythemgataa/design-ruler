import AppKit
import QuartzCore

/// Centralized design constants shared across all overlay views.
/// Caseless enum prevents instantiation — access values as `DesignTokens.Pill.height`.
package enum DesignTokens {

    // MARK: - Pill layout

    package enum Pill {
        package static let height: CGFloat = 24
        package static let cornerRadius: CGFloat = 8
        package static let sectionGap: CGFloat = 2
        /// The glass is clear, so the tint is what makes it dark enough for white text on a white page.
        package static let glassTint = NSColor(white: 0, alpha: 0.75)
        package static let glassRed = NSColor(srgbRed: 0.9, green: 0.15, blue: 0.15, alpha: 0.8)
        package static let kerning: CGFloat = -0.36
        package static let labelGap: CGFloat = 4             // between a value and its letter
    }

    // MARK: - Colors

    package enum Color {
        package static let hoverRed: CGColor = CGColor(srgbRed: 1.0, green: 0.35, blue: 0.35, alpha: 1.0)
        package static let hoverRedFill: CGColor = CGColor(srgbRed: 1.0, green: 0.35, blue: 0.35, alpha: 0.06)
    }

    // MARK: - Animation durations (named speed tiers)

    package enum Animation {
        package static let fast: CFTimeInterval = 0.15
        package static let standard: CFTimeInterval = 0.2
        package static let slow: CFTimeInterval = 0.3
        package static let collapse: CFTimeInterval = 0.35
        package static let launch: CFTimeInterval = 0.9
        package static let edgeGlide: CFTimeInterval = 0.12   // crosshair arm to the next edge (arrow keys)
        package static let guideDraw: CFTimeInterval = 0.32   // a placed guide growing out of the click
        package static let guidePart: CFTimeInterval = 0.22   // a removed guide opening at the click
        package static let glassSplit: CFTimeInterval = 0.55  // a pill parting out of a drop
        package static let glassMorph: CFTimeInterval = 0.32  // a pill flowing into another shape
    }
}

/// Single source of truth for Core Animation compositing filter strings.
/// Caseless enum prevents instantiation — use `BlendMode.difference`.
package enum BlendMode {
    package static let difference: String = "differenceBlendMode"
}
