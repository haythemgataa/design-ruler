import XCTest
import GraticuleCore

/// The zoom lens's geometry and the easing of a zoom change.
final class LensTests: XCTestCase {
    func testTheLensOpensOverTheFirstDoublingThenGrowsWithEachMore() {
        XCTAssertFalse(Lens(zoom: 1).isOpen)
        XCTAssertEqual(Lens(zoom: 1).diameter, 0)
        XCTAssertEqual(Lens(zoom: 2).diameter, 320, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 4).diameter, 420, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 8).diameter, 520, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 16).diameter, 620, accuracy: 1e-9)
        XCTAssertEqual(Lens.largestDiameter, 620, accuracy: 1e-9)
        // Halfway through opening it is already most of the way out (it eases), and never past 2x's size
        let half = Lens(zoom: 1.5).diameter
        XCTAssertGreaterThan(half, 160)
        XCTAssertLessThan(half, 320)
    }

    func testItSitsOnACornerOfTheCursorsPixelAndEnlargesAroundItsMiddle() {
        // Pixel (200, 100) from the top left of a screen 500 points high, at 2 pixels a point
        let lens = Lens(zoom: 4, pixel: (200, 100), screenHeight: 500, scale: 2)
        XCTAssertEqual(lens.middle, CGPoint(x: 100, y: 450))          // a pixel boundary, so enlarged pixels land on whole pixels
        XCTAssertEqual(lens.focus, CGPoint(x: 100.25, y: 449.75))     // the pixel's middle
        XCTAssertEqual(lens.shown(lens.focus), lens.middle)
        // An edge 10 points right of the pixel's left side shows 4 times as far from the lens's middle,
        // less the half pixel from that side to the pixel's middle
        XCTAssertEqual(lens.shown(x: 110), 100 + (10 - 0.25) * 4, accuracy: 1e-9)
        XCTAssertEqual(lens.shown(y: 440), 450 - (10 - 0.25) * 4, accuracy: 1e-9)
    }

    func testTheGridComesInOverTheHalfStepBeforeItsZoom() {
        XCTAssertEqual(Lens(zoom: 4).gridStrength, 0)
        XCTAssertEqual(Lens(zoom: 6).gridStrength, 0.5, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 8).gridStrength, 1)
        XCTAssertEqual(Lens(zoom: 16).gridStrength, 1)
    }

    func testZStepsThroughWholeDoublingsAndBackToOne() {
        var control = ZoomControl()
        var seen: [CGFloat] = []
        for _ in 0..<5 { control.stepUp(); seen.append(control.target) }
        XCTAssertEqual(seen, [2, 4, 8, 16, 1])
        // From between two steps, Z goes to the next whole one
        control.nudge(by: 1.4)
        control.stepUp()
        XCTAssertEqual(control.target, 4)
    }

    func testScrollingAndPinchingStayBetweenOneAndTheHighestZoom() {
        var control = ZoomControl()
        control.nudge(by: -3)
        XCTAssertEqual(control.target, 1)
        control.nudge(by: 0.5)
        XCTAssertEqual(control.target, pow(2, 0.5), accuracy: 1e-9)
        control.nudge(by: 100)
        XCTAssertEqual(control.target, LensLook.highestZoom)
    }

    func testAZoomChangeEasesInEqualRatiosAndLandsOnItsTarget() {
        var control = ZoomControl()
        control.stepUp()                                  // asks for 2x
        var zoom: CGFloat = 1
        var frames = 0
        while zoom != control.target, frames < 200 {
            let next = control.eased(from: zoom, after: 1.0 / 120)
            XCTAssertGreaterThan(next, zoom)
            XCTAssertLessThanOrEqual(next, control.target)
            zoom = next
            frames += 1
        }
        XCTAssertEqual(zoom, 2)
        XCTAssertLessThan(Double(frames) / 120, 0.6, "settles in about the zoom time")
        // The same share of the way in the same time, whatever the step: 2x to 4x moves like 1x to 2x
        control.stepUp()
        let fromTwo = control.eased(from: 2, after: 0.05)
        var first = ZoomControl(); first.stepUp()
        XCTAssertEqual(log2(fromTwo) - 1, log2(first.eased(from: 1, after: 0.05)), accuracy: 1e-9)
        // No time to ease (Reduce Motion): straight there
        XCTAssertEqual(control.eased(from: 2, after: 0.01, time: 0), 4)
    }
}
