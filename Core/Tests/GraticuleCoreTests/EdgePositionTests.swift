import XCTest
import GraticuleCore

/// Where an edge is on screen: every distance is measured from the corner of the cursor's pixel,
/// so `origin` ± distance is the edge itself wherever on that pixel the cursor is. The crosshair
/// draws from it; drawn from the cursor, its arms would end up to a pixel off, 2pt at 4x zoom.
final class EdgePositionTests: XCTestCase {
    func testDistancesAreMeasuredFromTheCornerOfTheCursorsPixel() throws {
        // The solid button on the white card spans x 44...124 and y 152...184
        for scale in [1, 2] {
            let shot = Screenshot(Scene.cards.image(scale: scale), scale: scale, borders: .never)
            for step in 0..<10 {
                let offset = CGFloat(step) / 10
                let edges = try XCTUnwrap(shot.detector.moved(to: CGPoint(x: 84 + offset, y: 168 + offset)))
                let pixel = 1 / CGFloat(scale)
                XCTAssertEqual(edges.origin.x, (84 + offset) - (84 + offset).truncatingRemainder(dividingBy: pixel), accuracy: 1e-9)
                XCTAssertEqual(edges.origin.x - (try XCTUnwrap(edges.left)).distance, 44, "left edge, cursor \(offset) into its pixel, \(scale)x")
                XCTAssertEqual(edges.origin.x + (try XCTUnwrap(edges.right)).distance, 124, "right edge")
                XCTAssertEqual(edges.origin.y - (try XCTUnwrap(edges.top)).distance, 152, "top edge")
                XCTAssertEqual(edges.origin.y + (try XCTUnwrap(edges.bottom)).distance, 184, "bottom edge")
            }
        }
    }

    func testALineWithNoEdgeCountsToTheScreensEdgeFromTheSameCorner() throws {
        // In the gap between the two cards nothing is above or below: the height is the screen's,
        // whatever part of its pixel the cursor is on
        let shot = Screenshot(Scene.cards.image(scale: 2), scale: 2, borders: .never)
        for offset in [CGFloat(0), 0.2, 0.49] {
            XCTAssertEqual(shot.reading(at: CGPoint(x: 252 + offset, y: 100 + offset)), Reading(40, 300))
        }
    }
}
