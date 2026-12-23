import XCTest
import GraticuleCore

/// A card whose border has the color its shadow starts at: nothing along its sides tells the
/// border from the shadow, except near the top, where the shadow is fainter. The pixels are those
/// an sRGB display's capture gave for a white card with a `#e5e7eb` border and a small shadow on a
/// `#f3f4f6` page. Drawn here pixel by pixel, since it is the exact numbers that matter.
final class BorderUnderShadowTests: XCTestCase {
    private typealias Pixel = (UInt8, UInt8, UInt8)
    private let page: Pixel = (241, 242, 245)
    private let line: Pixel = (225, 227, 232)
    // Outward from the border: where the shadow is in full (the sides), fainter (the top), and under the card
    private let beside: [Pixel] = [(227, 228, 231), (232, 233, 236), (236, 237, 240), (238, 239, 242), (240, 241, 244)]
    private let above: [Pixel] = [(236, 237, 240), (238, 239, 242), (240, 241, 244)]
    private let below: [Pixel] = [(215, 216, 218), (222, 222, 225), (227, 228, 231), (232, 233, 236), (236, 237, 240), (238, 239, 242), (240, 241, 244)]

    /// A 60 × 60pt card at 20, 10 on a 100 × 80pt page, at 2x. `divider`: a 1pt line of the
    /// border's color across its inside, 15pt down, touching the border on both sides.
    private func card(divider: Bool) -> CGImage {
        let (w, h) = (200, 160)
        let (left, top, right, bottom) = (40, 20, 160, 140)      // the border box, in pixels
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w {
            let dx = x < left ? left - 1 - x : x >= right ? x - right : -1     // pixels outside, sideways
            let dy = y < top ? top - 1 - y : y >= bottom ? y - bottom : -1
            var pixel: Pixel = (255, 255, 255)
            if dx < 0 && dy < 0 {
                let inBorder = x < left + 2 || x >= right - 2 || y < top + 2 || y >= bottom - 2
                if inBorder || (divider && (50...51).contains(y)) { pixel = line }
            } else if dy < 0 {
                // Beside the card: the shadow is fainter along its top 3 points
                let fade = y < top + 6 ? above : beside
                pixel = dx < fade.count ? fade[dx] : page
            } else if dx < 0 {
                let fade = y < top ? above : below
                pixel = dy < fade.count ? fade[dy] : page
            } else {
                pixel = page
            }
            let i = (y * w + x) * 4
            (pixels[i], pixels[i + 1], pixels[i + 2]) = pixel
        } }
        return pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        }
    }

    func testABorderIsFollowedToWhereItsShadowGivesItAway() {
        let image = card(divider: false)
        XCTAssertEqual(Screenshot(image, scale: 2, borders: .on).reading(at: CGPoint(x: 50, y: 50)), Reading(60, 60))
        XCTAssertEqual(Screenshot(image, scale: 2, borders: .off).reading(at: CGPoint(x: 50, y: 50)), Reading(58, 58))
    }

    /// A divider inside the card touches its border. Below it, the border still has to be followed
    /// up past the divider, to the top of the card where it can be told from the shadow.
    func testALineTouchingTheBorderDoesNotEndIt() {
        let image = card(divider: true)
        // Down: the card's bottom, 70. Up: the divider, whose near side is at 26
        XCTAssertEqual(Screenshot(image, scale: 2, borders: .off).reading(at: CGPoint(x: 50, y: 50)), Reading(58, 43))
        // The card's borders are its own. The divider is no one's: it runs into the card's border
        // at both ends and turns neither way
        XCTAssertEqual(Screenshot(image, scale: 2, borders: .on).reading(at: CGPoint(x: 50, y: 50)), Reading(60, 44))
        // Above the divider nothing is in the way
        XCTAssertEqual(Screenshot(image, scale: 2, borders: .on).reading(at: CGPoint(x: 50, y: 18)), Reading(60, 15))
    }
}
