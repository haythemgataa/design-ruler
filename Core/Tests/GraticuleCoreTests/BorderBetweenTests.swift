import XCTest
import GraticuleCore

/// A 1px border whose color lies between its card's and the page's, dithered as a wide-gamut
/// display's capture dithers what an AppKit view draws. The dither puts the border's second pixel
/// a level past its first on about one row in five, which must not read as a ramp running on to
/// the page: the card reads the same from every row and every column.
final class BorderBetweenTests: XCTestCase {
    func testADitheredBorderReadsTheSameOnEveryRowAndColumn() {
        let image = Scene.contrast.image(scale: 2, dither: 1)
        // The dark card on the light page and the white card on the dark page, 208 × 80 with their borders
        let cards = [CGRect(x: 24, y: 24, width: 208, height: 80), CGRect(x: 384, y: 24, width: 208, height: 80)]
        for mode in Borders.allCases {
            let shot = Screenshot(image, scale: 2, borders: mode)
            let expected = mode == .on ? Reading(208, 80) : Reading(206, 78)
            for card in cards {
                let inside = card.insetBy(dx: 2, dy: 2)
                var points: [CGPoint] = []
                for y in stride(from: inside.minY, to: inside.maxY, by: 0.5) { points.append(CGPoint(x: card.midX, y: y)) }
                for x in stride(from: inside.minX, to: inside.maxX, by: 0.5) { points.append(CGPoint(x: x, y: card.midY)) }
                let wrong = points.compactMap { point -> String? in
                    let reading = shot.reading(at: point)
                    return reading == expected ? nil : "\(reading?.description ?? "nothing") at \(point.x), \(point.y)"
                }
                XCTAssert(wrong.isEmpty, "\(mode), card at \(card.minX): should read \(expected) everywhere, read \(wrong.prefix(3).joined(separator: "; "))" + (wrong.count > 3 ? " and \(wrong.count - 3) more" : ""))
            }
        }
    }
}
