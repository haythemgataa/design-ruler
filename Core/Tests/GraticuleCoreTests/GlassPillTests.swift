import XCTest
import GraticuleCore

/// The glass pill's shapes: how large it is, and how its plates part and join.
final class GlassPillTests: XCTestCase {
    private let size = GlassPill.Content.size(width: 210, height: 48)

    func testTheSizeDoesntChangeWithTheNumbers() {
        // The value is on the move all the time: the pill mustn't breathe with it
        let width = GlassPill.size(of: size).width
        for (w, h) in [(0, 0), (1, 1111), (888, 9), (5120, 2880), (12000, 4)] {
            XCTAssertEqual(GlassPill.size(of: .size(width: w, height: h)).width, width)
        }
        XCTAssertEqual(GlassPill.size(of: size).height, 24)
        XCTAssertLessThan(GlassPill.size(of: .action("Clear")).width, width)
        // With the lens open, one plate wider, whatever the zoom
        let zoomed = GlassPill.size(of: .size(width: 210, height: 48, zoom: 2)).width
        XCTAssertGreaterThan(zoomed, width + 40)
        for zoom in [2.79, 9.999, 10, 16] as [CGFloat] {
            XCTAssertEqual(GlassPill.size(of: .size(width: 1, height: 9999, zoom: zoom)).width, zoomed)
        }
    }

    func testTheZoomAlwaysHasThreeDigits() {
        let shown = ([2, 2.785, 9.99, 9.996, 10, 12.34, 16] as [CGFloat]).map(PillRenderer.zoomDigits)
        XCTAssertEqual(shown, ["2.00", "2.79", "9.99", "10.0", "10.0", "12.3", "16.0"])
        // ...and is as wide as the size it is given
        for zoom in [2, 7.77, 16] as [CGFloat] {
            XCTAssertEqual(PillRenderer.zoom(zoom).size().width, PillRenderer.zoomSize.width, accuracy: 0.01)
        }
    }

    private func gap(_ frames: [CGRect]) -> CGFloat { frames[1].minX - frames[0].maxX }

    func testASplitStartsAsOneDropPartsAndComesToRest() {
        let drop = CGRect(x: 48, y: 0, width: 24, height: 24)
        let rest = [CGRect(x: 0, y: 0, width: 59, height: 24), CGRect(x: 61, y: 0, width: 59, height: 24)]
        let split = GlassPill.Morph(from: [drop, drop], to: rest, spread: [-0.5, 0.5], keepsText: [false, false], swing: 10, duration: 0.5)
        XCTAssertEqual(split.frames(at: 0), [drop, drop])
        let last = split.frames(at: 1)
        for (frame, end) in zip(last, rest) {
            XCTAssertEqual(frame.minX, end.minX, accuracy: 1e-9)
            XCTAssertEqual(frame.width, end.width, accuracy: 1e-9)
        }

        var letGo = false
        for i in 0...100 {
            let t = CGFloat(i) / 100, frames = split.frames(at: t)
            XCTAssertEqual((frames[0].minX + frames[1].maxX) / 2, 60, accuracy: 0.5, "it stays around its middle")
            if !split.joins(at: t) {
                // Letting go closer than this would snap a neck that still shows
                if !letGo { XCTAssertGreaterThan(gap(frames), 9, "the plates are apart when they let go") }
                letGo = true
                XCTAssertGreaterThanOrEqual(gap(frames), 2 - 1e-9, "and never touch again")
            }
        }
        XCTAssertTrue(letGo)
        XCTAssertEqual(split.textStrengths(at: 0), [0, 0])
        XCTAssertEqual(split.textStrengths(at: 1), [1, 1])
    }

    func testAThirdPlatePartsFromTheFrontAndTheOthersStayReadable() {
        // The lens opens: the zoom leaves W's plate, W and H make room
        let w = CGRect(x: 0, y: 0, width: 59, height: 24), h = CGRect(x: 61, y: 0, width: 59, height: 24)
        let rest = [CGRect(x: 0, y: 0, width: 50, height: 24), w.offsetBy(dx: 52, dy: 0), h.offsetBy(dx: 52, dy: 0)]
        let part = GlassPill.Morph(from: [w, w, h], to: rest, spread: [-1, 0, 1], keepsText: [false, true, true], swing: 8, duration: 0.3)
        XCTAssertEqual(part.frames(at: 0), [w, w, h])
        XCTAssertEqual(part.textStrengths(at: 0), [0, 1, 1])
        for i in 0...100 where !part.joins(at: CGFloat(i) / 100) {
            let frames = part.frames(at: CGFloat(i) / 100)
            XCTAssertGreaterThan(frames[1].minX - frames[0].maxX, 0)
            XCTAssertGreaterThan(frames[2].minX - frames[1].maxX, 0)
        }
        for (frame, end) in zip(part.frames(at: 1), rest) { XCTAssertEqual(frame.minX, end.minX, accuracy: 1e-9) }
    }

    func testJoiningIntoOneNeverLetsGo() {
        let two = [CGRect(x: -20, y: 0, width: 59, height: 24), CGRect(x: 41, y: 0, width: 59, height: 24)]
        let one = CGRect(x: 0, y: 0, width: 46, height: 24)
        let join = GlassPill.Morph(from: two, to: [one, one], spread: [0, 0], keepsText: [false, false], swing: 8, duration: 0.3)
        for i in 0...20 { XCTAssertTrue(join.joins(at: CGFloat(i) / 20)) }
        XCTAssertEqual(join.frames(at: 1), [one, one])
    }
}
