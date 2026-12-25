import AppKit
import CoreText
import QuartzCore

/// The pills' text and font. `GlassPill` draws them.
package enum PillRenderer {

    // MARK: - Text

    /// A value with its letter in front, "W 0210": the letter at half strength, the value in four
    /// digits, its leading zeros faint.
    package static func labeled(_ label: String, _ value: Int) -> NSAttributedString {
        let digits = String(min(value, 9999))
        let text = NSMutableAttributedString(string: label, attributes: labelLook)
        if digits.count < 4 { text.append(NSAttributedString(string: String(repeating: "0", count: 4 - digits.count), attributes: zeroLook)) }
        text.append(NSAttributedString(string: digits, attributes: valueLook))
        return text
    }

    /// How large `labeled` text is. All digits are as wide, so it only depends on the letter: measured
    /// once, as the value changes on every mouse move and measuring costs more than drawing it.
    package static func labeledSize(_ label: String) -> CGSize {
        if let known = labeledSizes[label] { return known }
        let size = labeled(label, 0).size()
        labeledSizes[label] = size
        return size
    }
    private static var labeledSizes: [String: CGSize] = [:]

    /// The lens's zoom, "× 2.00", "× 16.0": always three digits, so it doesn't change width.
    package static func zoom(_ zoom: CGFloat) -> NSAttributedString {
        let text = NSMutableAttributedString(string: "\u{00D7}", attributes: labelLook)
        text.append(NSAttributedString(string: zoomDigits(zoom), attributes: valueLook))
        return text
    }
    package static func zoomDigits(_ zoom: CGFloat) -> String {
        String(format: (zoom * 100).rounded() < 1000 ? "%.2f" : "%.1f", zoom)
    }
    package static let zoomSize = zoom(2).size()

    /// A word on its own, in white.
    package static func plain(_ text: String, size: CGFloat) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            .font: makeDesignFont(size: size), .foregroundColor: NSColor.white, .kern: DesignTokens.Pill.kerning,
        ])
    }

    private static let labelLook = look(opacity: 0.5, kerning: DesignTokens.Pill.labelGap)   // the space before the value
    private static let zeroLook = look(opacity: 0.2), valueLook = look(opacity: 1)

    private static func look(opacity: CGFloat, kerning: CGFloat = DesignTokens.Pill.kerning) -> [NSAttributedString.Key: Any] {
        [.font: font12, .foregroundColor: NSColor(white: 1, alpha: opacity), .kern: kerning]
    }

    // MARK: - Font factory

    /// SF Pro Semibold with 8 OpenType feature tags for monospaced digits and stylistic alternates.
    /// Public so consumers needing non-standard sizes (e.g., SelectionOverlay's size-11) can create their own font.
    package static func makeDesignFont(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        let tags = ["ss01", "ss02", "cv01", "cv02", "cv08", "cv12", "lnum", "tnum"]
        let features: [[String: Any]] = tags.map { tag in
            [kCTFontOpenTypeFeatureTag as String: tag, kCTFontOpenTypeFeatureValue as String: 1]
        }
        let desc = CTFontDescriptorCreateWithAttributes(
            [kCTFontFeatureSettingsAttribute: features] as CFDictionary
        )
        let ctFont = CTFontCreateCopyWithAttributes(base as CTFont, size, nil, desc)
        return ctFont as NSFont
    }

    private static let font12 = makeDesignFont(size: 12)
}
