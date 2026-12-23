import XCTest
import GraticuleCore

/// Arrow keys push a line to the next edge, Shift+arrow brings it back, and both stop at the ends.
final class ArrowKeyTests: XCTestCase {
    private func shot(_ scene: Scene, _ borders: Borders = .off) -> Screenshot {
        Screenshot(scene.image(scale: 2), scale: 2, borders: borders)
    }

    func testEachPressReachesTheNextEdge() {
        // From inside the white card (128, 80), rightward: its inside edge at 231, the next card
        // at 272 and its inside edge at 335, the dark page at 360, the dark card at 384 and its
        // inside edge at 591, the last card at 632 and its inside edge at 695, then the screen's edge.
        // A 1px border is too thin to be an area of its own, so no press stops inside one.
        XCTAssertEqual(shot(.cards).presses(.right, from: CGPoint(x: 128, y: 80)),
                       ["103", "144", "207", "232", "256", "463", "504", "567", "end"])
        XCTAssertEqual(shot(.cards).presses(.left, from: CGPoint(x: 128, y: 80)), ["103", "end"])
    }

    func testCountedBordersAreMarkedOnTheWay() {
        // A border counts where it is the border of the box the line ends in: leaving the first
        // card, and at the far side of each card the line has entered. Not where it reaches a card
        // from outside
        XCTAssertEqual(shot(.cards, .on).presses(.right, from: CGPoint(x: 128, y: 80)),
                       ["104+", "144", "208+", "232", "256", "464+", "504", "568+", "end"])
    }

    func testPressesPassThroughGradientsAndShadows() {
        // Down from the gradient button (84, 44): its bottom at 64, then the header gradient at
        // 168, its hard end at 208 and the white block's end at 236
        XCTAssertEqual(shot(.gradients).presses(.bottom, from: CGPoint(x: 84, y: 44)), ["20", "124", "164", "192", "end"])
        // Right from the shadowed card (140, 100): its edge at 240, the next card at 288 and its
        // end at 488, the white panel at 520, the card on it at 552 to 664, the panel's end at 696
        XCTAssertEqual(shot(.shadows).presses(.right, from: CGPoint(x: 140, y: 100)),
                       ["100", "148", "348", "380", "412", "524", "556", "end"])
    }

    func testShiftArrowBringsTheEdgeBack() throws {
        let detector = shot(.cards).detector
        let start = try XCTUnwrap(detector.moved(to: CGPoint(x: 128, y: 80)))
        let once = try XCTUnwrap(detector.incrementSkip(.right))
        let twice = try XCTUnwrap(detector.incrementSkip(.right))
        XCTAssertEqual([start.right?.distance, once.right?.distance, twice.right?.distance], [103, 144, 207])

        XCTAssertEqual(detector.decrementSkip(.right)?.right?.distance, 144)
        XCTAssertEqual(detector.decrementSkip(.right)?.right?.distance, 103)
        XCTAssertNil(detector.decrementSkip(.right), "already at the nearest edge")
        XCTAssertEqual(detector.skipCounts.right, 0)
    }

    func testPressesStopAtTheScreenEdge() throws {
        let detector = shot(.cards).detector
        _ = detector.moved(to: CGPoint(x: 128, y: 80))
        // One press runs the line to the screen's edge (no edge is left that way)
        let end = try XCTUnwrap(detector.incrementSkip(.left))
        XCTAssertNil(end.left)
        XCTAssertNil(detector.incrementSkip(.left), "nothing further: the press does nothing")
        XCTAssertNil(detector.incrementSkip(.left))
        XCTAssertEqual(detector.skipCounts.left, 1, "presses past the end don't pile up")
        XCTAssertEqual(detector.decrementSkip(.left)?.left?.distance, 103, "one Shift+arrow brings the last edge back")
    }

    func testAMouseMoveResetsThePresses() throws {
        let detector = shot(.cards).detector
        _ = detector.moved(to: CGPoint(x: 128, y: 80))
        _ = detector.incrementSkip(.right)
        XCTAssertEqual(detector.moved(to: CGPoint(x: 129, y: 80))?.right?.distance, 102)
        XCTAssertEqual(detector.skipCounts.right, 0)
    }
}
