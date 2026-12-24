import XCTest
import GraticuleCore

/// Lines pass through text, unless it counts (the T key) or doesn't sit on one color.
/// `SceneReadingsTests` reads the text scene with text passed through, on every kind of image;
/// this is the rest: text that counts, what is kept of the text handed over, arrow keys, drags.
/// The text's boxes are the scene's own, as a text finder would give them.
final class TextTests: XCTestCase {
    private let scene = Scene.text

    /// The text scene drawn in code, dithered, and captured from a screen.
    private func images() throws -> [(source: String, image: CGImage, scale: Int)] {
        var all: [(source: String, image: CGImage, scale: Int)] = [
            ("drawn at 2x", scene.image(scale: 2), 2),
            ("drawn at 1x", scene.image(scale: 1), 1),
            ("dithered", scene.image(scale: 2, dither: 1), 2),
        ]
        for tag in ["web-builtin", "appkit-builtin"] {
            all.append((tag, try XCTUnwrap(Fixture.image(scene: scene.name, tag: tag), "no capture of the text scene: \(tag)"), 2))
        }
        return all
    }

    private func label(_ text: String) -> CGRect {
        scene.labels.first { $0.text == text }!.rect
    }

    /// The pixels in a list of rectangles that don't overlap.
    private func area(_ rects: [CGRect]) -> CGFloat {
        var total: CGFloat = 0
        for rect in rects where !rect.isNull { total += rect.width * rect.height }
        return total
    }

    // MARK: - The scene's own numbers

    /// The readings the scene expects are those of the same page with no text on it.
    func testExpectedReadingsAreThoseOfThePageWithoutText() {
        var bare = scene
        bare.labels = []
        for mode in Borders.allCases {
            let shot = Screenshot(bare.image(scale: 2), scale: 2, borders: mode)
            for probe in scene.probes {
                XCTAssertEqual(shot.reading(at: probe.at), probe.expect[mode], "\(mode): \(probe.name)")
            }
        }
    }

    // MARK: - Text that counts

    /// With text counting, a line stops at the first letter on its way: short of the box, never past it.
    func testLinesStopAtTextThatCounts() throws {
        for (source, image, scale) in try images() {
            for mode in Borders.allCases {
                let shot = Screenshot(scene, image, scale: scale, borders: mode, textCounts: true)
                for probe in scene.probes {
                    let reading = shot.reading(at: probe.at)
                    XCTAssert(scene.accepts(reading, at: probe, mode, textCounts: true),
                              "\(source), \(mode): \(probe.name) read \(reading?.description ?? "nothing"), the box is \(probe.expect[mode]!)")
                }
            }
        }
    }

    /// Text that counts reads as it did before there was any text to pass through: knowing where
    /// the text is changes nothing about a hover or a drag.
    func testTextThatCountsReadsAsBefore() throws {
        for (source, image, scale) in try images() {
            for mode in Borders.allCases {
                let before = Screenshot(image, scale: scale, borders: mode)
                let counting = Screenshot(scene, image, scale: scale, borders: mode, textCounts: true)
                for probe in scene.probes {
                    for offset in [CGFloat(-1.5), 0, 1.5] {
                        let point = CGPoint(x: probe.at.x + offset, y: probe.at.y + offset)
                        XCTAssertEqual(counting.reading(at: point), before.reading(at: point), "\(source), \(mode): \(probe.name)")
                    }
                }
            }
        }
    }

    // MARK: - What is kept of the text handed over

    func testTextOnOneColorIsKeptWithThatColor() throws {
        let alone = ["Billing", "Save changes", "Cancel", "Acme Inc.", "Paid", "$1,200.00", "Globex", "Due", "$860.00", "Shared inboxes, roles and an audit log."]
        for (source, image, scale) in try images() {
            let shot = Screenshot(scene, image, scale: scale, borders: .on)
            let areas = shot.detector.textAreas
            let margin = scale == 2 ? 3.0 : 2.0
            for (label, pixels) in zip(scene.labels, scene.textAreas(scale: scale)) where label.text != "Upgrade to the team plan" {
                // The label's box and its margin are covered, by one area or by several that share it
                let box = pixels.insetBy(dx: -margin, dy: -margin)
                let covered = area(areas.map { $0.rect.intersection(box) })
                XCTAssertEqual(covered, box.width * box.height, "\(source): \(label.text)")
                guard alone.contains(label.text) else { continue }
                let area = try XCTUnwrap(areas.first { $0.rect == box }, "\(source): \(label.text) has an area of its own")
                // What it sits on: the blue button, the dark card, or white. A capture holds its
                // display's numbers for them, so only code-drawn images are checked to the level
                guard source.hasPrefix("drawn") else { continue }
                let want: SIMD3<UInt8> = label.text == "Save changes" ? [64, 122, 237] : label.text.hasPrefix("Shared") ? [43, 43, 43] : [255, 255, 255]
                XCTAssertEqual(area.ground, want, "\(source): \(label.text)")
            }
        }
    }

    func testTextOnAGradientStaysInTheWay() throws {
        let banner = label("Upgrade to the team plan")
        for (source, image, scale) in try images() {
            let shot = Screenshot(scene, image, scale: scale, borders: .on)
            let pixels = banner.applying(CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
            XCTAssertFalse(shot.detector.textAreas.contains { $0.rect.intersects(pixels) }, "\(source): no area over the banner's label")
            // From the banner's left padding the line stops at the label's first letter
            let reading = try XCTUnwrap(shot.reading(at: CGPoint(x: 33, y: 256)))
            XCTAssertEqual(reading.h, 80, source)
            XCTAssert(reading.w >= 9 + 9 && reading.w < 9 + 24, "\(source): stops at the U, read \(reading)")
        }
    }

    /// A screen is read a tile at a time, and where tiles overlap a line comes twice, or in two pieces.
    func testTextHandedOverInPiecesAddsUp() {
        let image = scene.image(scale: 2)
        let boxes = scene.textAreas(scale: 2)
        let whole = Screenshot(image, scale: 2, borders: .on, text: boxes)

        let pieces = Screenshot(image, scale: 2, borders: .on)
        pieces.detector.addText(Array(boxes[..<6]))
        XCTAssertFalse(pieces.detector.textAreas.isEmpty)
        // The second tile repeats two lines of the first, and has one of them cut short
        var second = Array(boxes[4...])
        second[0].size.width -= 120
        pieces.detector.addText(second)

        XCTAssertEqual(pieces.detector.textAreas.map(\.rect), whole.detector.textAreas.map(\.rect), "the same areas, none twice")
        for probe in scene.probes {
            XCTAssertEqual(pieces.reading(at: probe.at), whole.reading(at: probe.at), probe.name)
        }
    }

    func testAreasNeverOverlap() {
        let image = scene.image(scale: 2)
        // Two finds of one line that differ by a few pixels, and a box across two lines
        let line = label("payments get one reminder, then a second").applying(CGAffineTransform(scaleX: 2, y: 2))
        let boxes = [line, line.offsetBy(dx: 7, dy: 2), line.insetBy(dx: 40, dy: -12)]
        let shot = Screenshot(image, scale: 2, borders: .on, text: boxes)
        let areas = shot.detector.textAreas.map(\.rect)
        XCTAssertFalse(areas.isEmpty)
        for (index, area) in areas.enumerated() {
            for other in areas[(index + 1)...] { XCTAssertFalse(area.intersects(other), "\(area) and \(other)") }
        }
    }

    func testBoxesOffTheCaptureAreLeftOut() {
        let image = scene.image(scale: 2)
        let off = [CGRect(x: -500, y: 100, width: 80, height: 30), CGRect(x: 100, y: 5000, width: 80, height: 30),
                   CGRect(x: -2, y: 100, width: 1, height: 30), CGRect(x: 100, y: 100, width: 0, height: 30),
                   CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), .null, .infinite]
        for box in off {
            XCTAssert(Screenshot(image, scale: 2, borders: .on, text: [box]).detector.textAreas.isEmpty, "\(box)")
        }
        let shot = Screenshot(image, scale: 2, borders: .on, text: off)
        XCTAssert(shot.detector.textAreas.isEmpty)
        XCTAssertEqual(shot.reading(at: CGPoint(x: 31, y: 94)), Screenshot(image, scale: 2, borders: .on).reading(at: CGPoint(x: 31, y: 94)))
    }

    /// A box that isn't kept (it is on more than one color, or covers everything) changes nothing
    /// for the boxes it overlaps.
    func testABoxThatFailsDoesNotTakeOthersWithIt() {
        let image = scene.image(scale: 2)
        let good = scene.textAreas(scale: 2)
        let alone = Screenshot(image, scale: 2, borders: .on, text: good).detector.textAreas
        // The whole capture, most of it, a box across the card's edge and half its paragraph, the infinite one
        let bad = [CGRect(x: 0, y: 0, width: image.width, height: image.height), CGRect(x: 10, y: 10, width: image.width - 20, height: image.height - 20),
                   CGRect(x: 20, y: 100, width: 300, height: 120), .infinite]
        let among = Screenshot(image, scale: 2, borders: .on, text: bad + good + bad).detector.textAreas
        XCTAssertEqual(among, alone)
    }

    /// A box that lies inside another is covered by it: the same areas as without it.
    func testABoxInsideAnotherAddsNothing() {
        let image = scene.image(scale: 2)
        let good = scene.textAreas(scale: 2)
        let alone = Screenshot(image, scale: 2, borders: .on, text: good).detector.textAreas
        let inside: [CGRect] = good.map { $0.insetBy(dx: 12, dy: 8) }
        let after: [CGRect] = good + inside, before: [CGRect] = inside + good
        XCTAssertEqual(Screenshot(image, scale: 2, borders: .on, text: after).detector.textAreas, alone)
        let cut: [CGRect] = Screenshot(image, scale: 2, borders: .on, text: before).detector.textAreas.map(\.rect)
        XCTAssertEqual(area(cut), area(alone.map(\.rect)), "the same pixels, cut up another way")
    }

    // MARK: - Drags

    /// A drag around a paragraph snaps to the paragraph, whether lines pass through text or not.
    func testADragAroundAParagraphSnapsToIt() throws {
        let lines = scene.labels[1...4].map(\.rect)
        let paragraph = lines.dropFirst().reduce(lines[0]) { $0.union($1) }
        for (source, image, scale) in try images() {
            let before = Screenshot(image, scale: scale, borders: .on).snap(paragraph.insetBy(dx: -6, dy: -6))
            for counts in [false, true] {
                let shot = Screenshot(scene, image, scale: scale, borders: .on, textCounts: counts)
                let snapped = try XCTUnwrap(shot.snap(paragraph.insetBy(dx: -6, dy: -6)), source)
                XCTAssertEqual(snapped, before, "\(source): the same snap as without any text handed over")
                XCTAssert(paragraph.insetBy(dx: -1, dy: -1).contains(snapped), "\(source): \(snapped) lies in the paragraph \(paragraph)")
                XCTAssert(snapped.width > paragraph.width - 12 && snapped.height > paragraph.height - 14, "\(source): \(snapped) is the whole paragraph")
            }
        }
    }

    // MARK: - Arrow keys

    /// Distances as `presses` gives them, with a line that stops at text checked against where the
    /// text is: `between` holds the least and the most each such stop may be.
    private func check(_ got: [String], _ want: [String], between: [ClosedRange<Double>] = [], _ message: String,
                       file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(got.count, want.count, "\(message): \(got)", file: file, line: line)
        var ranges = between[...]
        for (g, w) in zip(got, want) {
            if w == "text" {
                let range = ranges.removeFirst()
                XCTAssert(Double(g).map(range.contains) ?? false, "\(message): \(g) should stop at text, within \(range), in \(got)", file: file, line: line)
            } else {
                XCTAssertEqual(g, w, "\(message): \(got)", file: file, line: line)
            }
        }
    }

    func testArrowKeysPassThroughText() throws {
        for (source, image, scale) in try images() where scale == 2 {
            let shot = Screenshot(scene, image, scale: scale, borders: .off)
            // Along the table's first row from its left padding (375): its inside ends at 695
            check(shot.presses(.right, from: CGPoint(x: 375, y: 115)), ["320", "end"], "\(source), right")
            // Leftward: the table's inside edge at 369, the card at 344, then through the paragraph's
            // third line to the card's inside edge at 25
            check(shot.presses(.left, from: CGPoint(x: 375, y: 115)), ["6", "31", "350", "end"], "\(source), left")
            // Up from under the paragraph, through its four lines to the card's inside edge at 25
            check(shot.presses(.top, from: CGPoint(x: 180, y: 170)), ["145", "end"], "\(source), up")
        }
    }

    func testArrowKeysSkipTextThatCountsABlockAtATime() throws {
        for (source, image, scale) in try images() where scale == 2 {
            let shot = Screenshot(scene, image, scale: scale, borders: .off, textCounts: true)
            // One press per cell, however many letters it has. Each stop is at the cell's first letter
            let cells: [ClosedRange<Double>] = ["Acme Inc.", "Paid", "$1,200.00"].map { name in
                let gap = Double(label(name).minX) - 375
                return gap...(gap + 8)
            }
            check(shot.presses(.right, from: CGPoint(x: 375, y: 115)), ["text", "text", "text", "320", "end"], between: cells, "\(source), right")
            // Up through the paragraph: its lines touch, so they are one block. The line stops
            // in the last one, and one press takes it to the card's inside edge
            let lastLine = 170 - Double(label("with the account manager in copy.").maxY)
            check(shot.presses(.top, from: CGPoint(x: 180, y: 170)), ["text", "145", "end"], between: [lastLine...(lastLine + 20)], "\(source), up")
        }
    }

    func testShiftArrowComesBackThroughText() throws {
        let detector = Screenshot(scene, scene.image(scale: 2), scale: 2, borders: .off, textCounts: true).detector
        _ = detector.moved(to: CGPoint(x: 375, y: 115))
        let first = try XCTUnwrap(detector.incrementSkip(.right)?.right?.distance)
        let second = try XCTUnwrap(detector.incrementSkip(.right)?.right?.distance)
        XCTAssertEqual(detector.incrementSkip(.right)?.right?.distance, 320)
        XCTAssertEqual(detector.decrementSkip(.right)?.right?.distance, second)
        XCTAssertEqual(detector.decrementSkip(.right)?.right?.distance, first)
    }

    // MARK: - Switching while the cursor is still

    func testSwitchingRereadsAndStartsThePressesOver() throws {
        let detector = Screenshot(scene, scene.image(scale: 2), scale: 2, borders: .off).detector
        XCTAssertEqual(detector.moved(to: CGPoint(x: 375, y: 115))?.right?.distance, 320)
        XCTAssertNotNil(detector.incrementSkip(.right))
        XCTAssertEqual(detector.skipCounts.right, 1)

        detector.passesThroughText = false
        let stopped = try XCTUnwrap(detector.reread()?.right?.distance)
        XCTAssert(stopped < 20, "at the first cell's text, read \(stopped)")
        XCTAssertEqual(detector.skipCounts.right, 0, "the presses counted edges with text passed through")

        detector.passesThroughText = true
        XCTAssertEqual(detector.reread()?.right?.distance, 320)
    }

    /// Text found after the overlay is up changes the reading under a still cursor, presses kept.
    func testTextFoundLaterChangesTheReadingInPlace() throws {
        let detector = Screenshot(scene.image(scale: 2), scale: 2, borders: .off).detector
        let before = try XCTUnwrap(detector.moved(to: CGPoint(x: 375, y: 115))?.right?.distance)
        XCTAssert(before < 20, "no text known yet: the line stops at the first cell, read \(before)")
        detector.addText(scene.textAreas(scale: 2))
        XCTAssertEqual(detector.reread()?.right?.distance, 320)
        XCTAssertNil(Screenshot(scene.image(scale: 2), scale: 2, borders: .off).detector.reread(), "nothing to read again before the first move")
    }
}
