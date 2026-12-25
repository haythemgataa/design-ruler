import XCTest
import GraticuleCore

/// The zoom lens's geometry and the easing of a zoom change.
final class LensTests: XCTestCase {
    func testTheLensOpensOverTheFirstDoublingThenGrowsWithEachMore() {
        XCTAssertFalse(Lens(zoom: 1).isOpen)
        XCTAssertEqual(Lens(zoom: 1).diameter, 0)
        XCTAssertEqual(Lens(zoom: 2).diameter, 440, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 4).diameter, 500, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 8).diameter, 560, accuracy: 1e-9)
        XCTAssertEqual(Lens(zoom: 16).diameter, 620, accuracy: 1e-9)
        XCTAssertEqual(Lens.largestDiameter, 620, accuracy: 1e-9)
        // Halfway through opening it is already most of the way out (it eases), and never past 2x's size
        let half = Lens(zoom: 1.5).diameter
        XCTAssertGreaterThan(half, 220)
        XCTAssertLessThan(half, 440)
    }

    func testAGuidesLensIsCenteredOnThePixelBoundaryTheGuideIsOn() {
        // Across, the boundary before pixel 200; down, the middle of pixel 100
        let lens = Lens(zoom: 16, spot: CGPoint(x: 200, y: 100.5), screenHeight: 500, scale: 2)
        XCTAssertEqual(lens.middle, CGPoint(x: 100, y: 450))
        XCTAssertEqual(lens.focus, CGPoint(x: 100, y: 449.75))
        XCTAssertEqual(lens.shown(x: 100), 100, "a guide there runs through the lens's middle")
    }

    /// Every point of a path, in order, and where each of its pieces starts.
    private func points(of path: CGPath) -> [[CGPoint]] {
        var pieces: [[CGPoint]] = []
        path.applyWithBlock { element in
            let point = element.pointee.points[0]
            if element.pointee.type == .moveToPoint { pieces.append([point]) } else { pieces[pieces.count - 1].append(point) }
        }
        return pieces
    }

    func testLinesAreEnlargedInTheFlatMiddleAndBackInTheirPlaceAtTheRim() {
        for zoom in [2, 4, 16] as [CGFloat] {
            let radius = Lens(zoom: zoom).radius, flat = Lens(zoom: zoom).flatRadius
            func shown(_ distance: CGFloat) -> CGFloat? { LensLines.shown(distance, zoom: zoom, radius: radius) }
            XCTAssertEqual(shown(10)!, 10 * zoom, accuracy: 1e-9)
            XCTAssertEqual(shown(flat / zoom)!, flat, accuracy: 1e-9)
            XCTAssertEqual(shown(radius)!, radius, accuracy: 0.01)
            XCTAssertNil(shown(radius + 1))
            // Farther out always shows farther out, and the two directions agree
            var last: CGFloat = 0
            for distance in stride(from: 1, to: radius, by: 5) {
                let r = shown(distance)!
                XCTAssertGreaterThan(r, last)
                XCTAssertEqual(LensLines.place(shownAt: r, zoom: zoom, radius: radius), distance, accuracy: 0.01)
                last = r
            }
        }
    }

    func testALineThroughTheMiddleRunsStraightFromRimToRim() {
        let lens = Lens(zoom: 4, focus: CGPoint(x: 700, y: 400))
        let pieces = points(of: lens.path(from: CGPoint(x: 700, y: 0), to: CGPoint(x: 700, y: 900)))
        XCTAssertEqual(pieces.count, 1, "in one piece")
        XCTAssertTrue(pieces[0].allSatisfy { abs($0.x - 700) < 1e-9 }, "straight")
        XCTAssertEqual(pieces[0].first!.y, 400 - lens.radius, accuracy: 0.1)
        XCTAssertEqual(pieces[0].last!.y, 400 + lens.radius, accuracy: 0.1)
        XCTAssertEqual(pieces[0].map(\.y), pieces[0].map(\.y).sorted(), "never doubling back")
    }

    func testALineOffTheMiddleBowsOutAndMeetsItselfAtTheRim() {
        for zoom in [2, 4, 16] as [CGFloat] {
            let lens = Lens(zoom: zoom, focus: CGPoint(x: 700, y: 400))
            for x in [702, 730, 860] as [CGFloat] {
                let pieces = points(of: lens.path(from: CGPoint(x: x, y: -500), to: CGPoint(x: x, y: 1500)))
                XCTAssertEqual(pieces.count, 1)
                for point in pieces[0] where hypot(point.x - 700, point.y - 400) < lens.flatRadius - 0.01 {
                    XCTAssertEqual(point.x, 700 + (x - 700) * zoom, accuracy: 1e-6, "exactly on the enlarged picture")
                }
                for end in [pieces[0].first!, pieces[0].last!] {
                    XCTAssertEqual(end.x, x, accuracy: 0.1, "where the line outside is")
                    XCTAssertEqual(hypot(end.x - 700, end.y - 400), lens.radius, accuracy: 0.1)
                }
                XCTAssertGreaterThanOrEqual(pieces[0].map(\.x).min()!, x - 0.1, "it only ever bows away from the middle")
            }
        }
    }

    func testAPieceOfALineStaysAPieceAndOneOutsideTheLensIsEmpty() {
        let lens = Lens(zoom: 2, focus: CGPoint(x: 700, y: 400))
        let short = points(of: lens.path(from: CGPoint(x: 710, y: 390), to: CGPoint(x: 710, y: 420)))
        XCTAssertEqual(short.count, 1)
        XCTAssertEqual(short[0].first!.y, 380, accuracy: 1e-6)
        XCTAssertEqual(short[0].last!.y, 440, accuracy: 1e-6)
        XCTAssertTrue(lens.path(from: CGPoint(x: 930, y: 0), to: CGPoint(x: 930, y: 900)).isEmpty)
        XCTAssertTrue(Lens(zoom: 1).path(from: .zero, to: CGPoint(x: 9, y: 9)).isEmpty, "closed")
    }

    func testAnEdgeIsMarkedOnlyWhereTheLensShowsIt() {
        let lens = Lens(zoom: 2, focus: CGPoint(x: 700, y: 400))
        XCTAssertEqual(lens.reach(of: 50)!, 100, accuracy: 1e-9)
        XCTAssertEqual(lens.reach(of: lens.flatRadius / 2)!, lens.flatRadius, accuracy: 1e-9)
        XCTAssertNil(lens.reach(of: lens.flatRadius / 2 + 1), "in the curved edge")
        XCTAssertNil(lens.reach(of: lens.radius + 10), "past the rim")
    }

    func testABoxSideStopsWhereTheLensStopsShowingIt() {
        let lens = Lens(zoom: 2, focus: CGPoint(x: 700, y: 400)), flat = lens.flatRadius / 2
        func part(_ ax: CGFloat, _ bx: CGFloat, y: CGFloat = 400) -> (from: CGPoint, to: CGPoint)? {
            lens.shownPart(from: CGPoint(x: ax, y: y), to: CGPoint(x: bx, y: y))
        }
        // Both ends in the flat middle, or both past the rim: all of it
        XCTAssertEqual(part(690, 740)?.to.x, 740)
        XCTAssertEqual(part(0, 2000)?.from.x, 0)
        // An end in the curved edge: up to the flat middle, on that side only
        XCTAssertEqual(part(690, 700 + flat + 20)!.to.x, 700 + flat, accuracy: 1e-9)
        XCTAssertEqual(part(690, 700 + flat + 20)!.from.x, 690)
        XCTAssertEqual(part(700 - flat - 20, 2000)!.from.x, 700 - flat, accuracy: 1e-9)
        // All of it in the curved edge
        XCTAssertNil(part(700 + flat + 5, 700 + flat + 20))
        XCTAssertNil(part(690, 740, y: 400 + flat + 10))
    }

    func testTheZoomIsToldFromTheMomentTheLensOpensUntilItStartsToClose() {
        XCTAssertNil(Lens(zoom: 1).toldZoom)
        XCTAssertEqual(Lens(zoom: 1.2).toldZoom, 2, "it only passes through less than 2x")
        XCTAssertEqual(Lens(zoom: 5.5).toldZoom, 5.5)
        var closing = Lens(zoom: 5.5)
        closing.isClosing = true
        XCTAssertNil(closing.toldZoom)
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
        control.stepUp()
        control.nudge(by: 0.4)
        control.stepUp()
        XCTAssertEqual(control.target, 4)
    }

    func testScrollingAndPinchingStayBetweenTwoAndTheHighestZoom() {
        var control = ZoomControl()
        control.nudge(by: -3)
        XCTAssertEqual(control.target, 1)
        control.nudge(by: 0.5)
        XCTAssertEqual(control.target, 2)
        control.nudge(by: 0.5)
        XCTAssertEqual(control.target, pow(2, 1.5), accuracy: 1e-9)
        control.nudge(by: 100)
        XCTAssertEqual(control.target, LensLook.highestZoom)
    }

    func testTheLensOpensStraightTo2xAndClosesStraightTo1x() {
        // Scrolled in tiny steps, as a trackpad does: never anything between 1x and 2x
        var control = ZoomControl()
        var seen: [CGFloat] = []
        for _ in 0..<40 { control.nudge(by: 0.02); seen.append(control.target) }
        for _ in 0..<80 { control.nudge(by: -0.02); seen.append(control.target) }
        XCTAssertFalse(seen.contains { $0 > 1 && $0 < 2 })
        XCTAssertEqual(seen.last, 1)
        XCTAssertTrue(seen.contains { $0 > 2 }, "past 2x it is smooth")
        // A touch isn't enough to open it or close it
        control.nudge(by: 0.05)
        XCTAssertEqual(control.target, 1)
        control.startGesture()
        control.nudge(by: 0.12)
        XCTAssertEqual(control.target, 1, "a new scroll starts over")
        control.nudge(by: 0.12)
        XCTAssertEqual(control.target, 2)
        control.nudge(by: -0.1)
        XCTAssertEqual(control.target, 2)
        control.nudge(by: -0.1)
        XCTAssertEqual(control.target, 1)
        // One notch of a wheel is enough for either
        control.nudge(by: 0.25)
        XCTAssertEqual(control.target, 2)
        control.nudge(by: -0.25)
        XCTAssertEqual(control.target, 1)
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
