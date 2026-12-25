import XCTest
import GraticuleCore

/// Lines pass through text and icons, unless they count (the T key) or don't sit on one ground.
/// `SceneReadingsTests` reads the text and marks scenes with them passed through, on every kind
/// of image; this is the rest: ink that counts, what is ink and what isn't, arrow keys, drags.
/// The text's boxes are the scenes' own, as a text finder would give them.
final class TextTests: XCTestCase {
    private let scene = Scene.text

    /// A scene drawn in code, dithered, and captured from a screen. Drawn once: the dithered
    /// image takes seconds in a debug build.
    private func images(of scene: Scene = .text) throws -> [(source: String, image: CGImage, scale: Int)] {
        if let drawn = Self.drawn[scene.name] { return drawn }
        var all: [(source: String, image: CGImage, scale: Int)] = [
            ("drawn at 2x", scene.image(scale: 2), 2),
            ("drawn at 1x", scene.image(scale: 1), 1),
            ("dithered", scene.image(scale: 2, dither: 1), 2),
        ]
        for tag in ["web-builtin", "appkit-builtin"] {
            all.append((tag, try XCTUnwrap(Fixture.image(scene: scene.name, tag: tag), "no capture of the \(scene.name) scene: \(tag)"), 2))
        }
        Self.drawn[scene.name] = all
        return all
    }

    private static var drawn: [String: [(source: String, image: CGImage, scale: Int)]] = [:]

    private func label(_ text: String, in scene: Scene = .text) -> CGRect {
        scene.labels.first { $0.text == text }!.rect
    }

    /// The pixels in a list of rectangles that don't overlap.
    private func area(_ rects: [CGRect]) -> CGFloat {
        var total: CGFloat = 0
        for rect in rects where !rect.isNull { total += rect.width * rect.height }
        return total
    }

    /// The fading rectangles that lie over `rect`, a rect in points.
    private func areas(of shot: Screenshot, over rect: CGRect, scale: Int) -> [ColorMap.TextArea] {
        let pixels = rect.applying(CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
        return shot.detector.textAreas.filter { $0.rect.intersects(pixels) }
    }

    // MARK: - The scenes' own numbers

    /// The readings the scenes expect are those of the same page with no text and no icons on it.
    func testExpectedReadingsAreThoseOfThePageWithoutInk() {
        for scene in [Scene.text, .marks] {
            var bare = scene
            bare.labels = []
            bare.marks = []
            for mode in Borders.allCases {
                let shot = Screenshot(bare.image(scale: 2), scale: 2, borders: mode, text: nil)
                for probe in scene.probes {
                    XCTAssertEqual(shot.reading(at: probe.at), probe.expect[mode], "\(scene.name), \(mode): \(probe.name)")
                }
            }
        }
    }

    // MARK: - Ink that counts

    /// With text counting, a line stops at the first letter or icon on its way: short of the box,
    /// never past it.
    func testLinesStopAtInkThatCounts() throws {
        for scene in [Scene.text, .marks] {
            for (source, image, scale) in try images(of: scene) {
                for mode in Borders.allCases {
                    let shot = Screenshot(scene, image, scale: scale, borders: mode, textCounts: true)
                    for probe in scene.probes {
                        let reading = shot.reading(at: probe.at)
                        XCTAssert(scene.accepts(reading, at: probe, mode, textCounts: true),
                                  "\(scene.name), \(source), \(mode): \(probe.name) read \(reading?.description ?? "nothing"), the box is \(probe.expect[mode]!)")
                    }
                }
            }
        }
    }

    /// Ink that counts reads as it did before any of it was known: knowing where the ink is
    /// changes nothing about a hover or a drag.
    func testInkThatCountsReadsAsBefore() throws {
        for scene in [Scene.text, .marks] {
            for (source, image, scale) in try images(of: scene) {
                for mode in Borders.allCases {
                    let before = Screenshot(image, scale: scale, borders: mode, text: nil)
                    let counting = Screenshot(scene, image, scale: scale, borders: mode, textCounts: true)
                    for probe in scene.probes {
                        for offset in [CGFloat(-1.5), 0, 1.5] {
                            let point = CGPoint(x: probe.at.x + offset, y: probe.at.y + offset)
                            XCTAssertEqual(counting.reading(at: point), before.reading(at: point), "\(scene.name), \(source), \(mode): \(probe.name)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - What is ink

    /// A line of text on one color fades as one rectangle, tight around its letters, in the
    /// color it sits on.
    func testTextOnOneColorFadesInThatColor() throws {
        for (source, image, scale) in try images() {
            let shot = Screenshot(scene, image, scale: scale, borders: .on)
            for label in scene.labels where label.text != "Upgrade to the team plan" {
                let over = areas(of: shot, over: label.rect, scale: scale)
                XCTAssertFalse(over.isEmpty, "\(source): \(label.text) fades")
                let pixels = label.rect.applying(CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
                // Within the line box and a point around it, and most of its width. A paragraph's
                // lines touch, so a rectangle may be cut by the one above or below
                let covered = over.dropFirst().reduce(over[0].rect) { $0.union($1.rect) }
                XCTAssert(pixels.insetBy(dx: -CGFloat(2 * scale), dy: -CGFloat(2 * scale)).contains(covered), "\(source): \(label.text): \(covered) lies in \(pixels)")
                XCTAssert(covered.width > pixels.width - CGFloat(12 * scale), "\(source): \(label.text): \(covered) is as wide as \(pixels)")
                // What it sits on: the blue button, the dark card, or white. A capture holds its
                // display's numbers for them, so only code-drawn images are checked to the level
                guard source.hasPrefix("drawn") else { continue }
                let want: SIMD3<UInt8> = label.text == "Save changes" ? [64, 122, 237] : label.text.hasPrefix("Shared") ? [43, 43, 43] : [255, 255, 255]
                for area in over { XCTAssertEqual(area.ground, want, "\(source): \(label.text)") }
            }
        }
    }

    /// A gentle gradient is one ground: lines pass through the text on it. It has no one color
    /// to fade a whole line into, so what fades is each letter into the color around it.
    func testTextOnAGentleGradientPasses() throws {
        let banner = label("Upgrade to the team plan")
        for (source, image, scale) in try images() {
            let shot = Screenshot(scene, image, scale: scale, borders: .on)
            XCTAssertEqual(shot.reading(at: CGPoint(x: 33, y: 256)), Reading(320, 80), source)
            for area in areas(of: shot, over: banner, scale: scale) {
                XCTAssert(area.rect.width < banner.width * CGFloat(scale) / 2, "\(source): \(area.rect) is a letter or a few, not the line")
            }
        }
    }

    /// Stripes are no one ground: the text on them stays in the way, and doesn't fade.
    func testTextOnNoOneGroundStaysInTheWay() throws {
        let scene = Scene.marks
        let stays = label("Stays", in: scene)
        for (source, image, scale) in try images(of: scene) {
            let shot = Screenshot(scene, image, scale: scale, borders: .on)
            XCTAssert(areas(of: shot, over: stays, scale: scale).isEmpty, "\(source): nothing fades on the banner")
            // Along a stripe from the banner's left end, the line stops at the label's first letter
            let reading = try XCTUnwrap(shot.reading(at: CGPoint(x: 136, y: 245)))
            XCTAssertEqual(reading.h, 2, source)
            XCTAssert(reading.w >= 8 + 10 && reading.w < 8 + 30, "\(source): stops at the S, read \(reading)")
        }
    }

    /// Icons and small text are ink without a finder saying so. Letters too large to be taken
    /// for icons aren't: they wait for the finder's box.
    func testSmallMarksNeedNoFinder() throws {
        let scene = Scene.marks
        for (source, image, scale) in try images(of: scene) where scale == 2 {
            for mode in Borders.allCases {
                let alone = Screenshot(image, scale: scale, borders: mode)
                for probe in scene.probes where probe.name.contains("list") || probe.name.contains("toolbar") || probe.name.contains("cursor") {
                    XCTAssertEqual(alone.reading(at: probe.at), probe.expect[mode], "\(source), \(mode): \(probe.name)")
                }
                let headline = try XCTUnwrap(alone.reading(at: CGPoint(x: 378, y: 130)))
                XCTAssert(headline.w < 60, "\(source), \(mode): the line stops at the S, read \(headline)")
                let found = Screenshot(scene, image, scale: scale, borders: mode)
                XCTAssertEqual(found.reading(at: CGPoint(x: 378, y: 130)), mode == .on ? Reading(328, 76) : Reading(326, 74), "\(source), \(mode)")
            }
        }
    }

    /// Every icon fades, and so does the folder its label's box starts in the middle of. The
    /// plain shapes, the grid and the badge don't: they are boxes.
    func testIconsFadeAndBoxesDoNot() throws {
        let scene = Scene.marks
        let icons = [CGRect(x: 40, y: 41, width: 16, height: 13), CGRect(x: 41, y: 68, width: 13, height: 16), CGRect(x: 40, y: 96, width: 16, height: 16),
                     CGRect(x: 384, y: 38, width: 16, height: 16), CGRect(x: 448, y: 38, width: 16, height: 16)]
        let boxes = [CGRect(x: 512, y: 38, width: 16, height: 16), CGRect(x: 544, y: 42, width: 8, height: 8), CGRect(x: 24, y: 168, width: 81, height: 41)]
        let badge = CGRect(x: 144, y: 178, width: 52, height: 20)
        for (source, image, scale) in try images(of: scene) {
            let shot = Screenshot(scene, image, scale: scale, borders: .on)
            for icon in icons {
                let over = areas(of: shot, over: icon, scale: scale).map { $0.rect.applying(CGAffineTransform(scaleX: 1 / CGFloat(scale), y: 1 / CGFloat(scale))) }
                XCTAssert(over.contains { $0.insetBy(dx: -0.5, dy: -0.5).contains(icon) }, "\(source): the icon at \(icon) fades whole, in \(over)")
            }
            for box in boxes {
                XCTAssert(areas(of: shot, over: box.insetBy(dx: 1, dy: 1), scale: scale).isEmpty, "\(source): the box at \(box) doesn't fade")
            }
            // The badge's label fades inside the badge: nothing reaches its edge
            let over = areas(of: shot, over: badge, scale: scale)
            XCTAssertFalse(over.isEmpty, "\(source): the badge's label fades")
            for area in over {
                let rect = area.rect.applying(CGAffineTransform(scaleX: 1 / CGFloat(scale), y: 1 / CGFloat(scale)))
                XCTAssert(badge.insetBy(dx: 2, dy: 1).contains(rect), "\(source): \(rect) lies inside the badge")
            }
        }
    }

    /// A screen's text can come in pieces, and where they overlap a line comes twice, or cut short.
    func testTextHandedOverInPiecesAddsUp() {
        let scene = Scene.marks
        let image = scene.image(scale: 2)
        let boxes = scene.textAreas(scale: 2)
        let whole = Screenshot(image, scale: 2, borders: .on, text: boxes)

        let pieces = Screenshot(image, scale: 2, borders: .on, text: nil)
        pieces.detector.addText(Array(boxes[..<4]))
        XCTAssertFalse(pieces.detector.textAreas.isEmpty)
        // The second piece repeats two lines of the first, and has one of them cut short
        var second = Array(boxes[2...])
        second[0].size.width -= 30
        pieces.detector.addText(second)

        XCTAssertEqual(Set(pieces.detector.textAreas), Set(whole.detector.textAreas), "the same areas, none twice")
        for probe in scene.probes {
            XCTAssertEqual(pieces.reading(at: probe.at), whole.reading(at: probe.at), probe.name)
        }
    }

    func testAreasNeverOverlap() throws {
        for scene in [Scene.text, .marks] {
            for (source, image, scale) in try images(of: scene) {
                // Two finds of one line that differ by a few pixels, and a box across two lines
                let line = scene.labels[1].rect.applying(CGAffineTransform(scaleX: CGFloat(scale), y: CGFloat(scale)))
                var boxes: [CGRect] = scene.textAreas(scale: scale)
                boxes += [line, line.offsetBy(dx: 7, dy: 2), line.insetBy(dx: 40, dy: -12)]
                let shot = Screenshot(image, scale: scale, borders: .on, text: boxes)
                let areas = shot.detector.textAreas.map(\.rect)
                XCTAssertFalse(areas.isEmpty)
                for (index, area) in areas.enumerated() {
                    for other in areas[(index + 1)...] { XCTAssertFalse(area.intersects(other), "\(scene.name), \(source): \(area) and \(other)") }
                }
            }
        }
    }

    /// A box that is off the capture, or is no line of text at all (the whole capture, a card
    /// and half of what is on it), changes nothing: a finder's box only says where to look for
    /// letters, and only what ends within reach of it is taken for one.
    func testABoxThatIsNoLineOfTextChangesNothing() {
        for scene in [Scene.text, .marks] {
            let image = scene.image(scale: 2)
            let good = scene.textAreas(scale: 2)
            let alone = Screenshot(image, scale: 2, borders: .on, text: good)
            let off = [CGRect(x: -500, y: 100, width: 80, height: 30), CGRect(x: 100, y: 5000, width: 80, height: 30),
                       CGRect(x: -2, y: 100, width: 1, height: 30), CGRect(x: 100, y: 100, width: 0, height: 30),
                       CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10), .null, .infinite]
            let bad = [CGRect(x: 0, y: 0, width: image.width, height: image.height), CGRect(x: 10, y: 10, width: image.width - 20, height: image.height - 20),
                       CGRect(x: 20, y: 100, width: 300, height: 120)]
            var all: [CGRect] = off
            all += bad
            all += good
            all += bad
            let among = Screenshot(image, scale: 2, borders: .on, text: all)
            XCTAssertEqual(Set(among.detector.textAreas), Set(alone.detector.textAreas), scene.name)
            for probe in scene.probes {
                XCTAssertEqual(among.reading(at: probe.at), alone.reading(at: probe.at), "\(scene.name): \(probe.name)")
            }
        }
    }

    /// A box that lies inside another adds nothing, whichever comes first.
    func testABoxInsideAnotherAddsNothing() {
        let image = scene.image(scale: 2)
        let good = scene.textAreas(scale: 2)
        let alone = Set(Screenshot(image, scale: 2, borders: .on, text: good).detector.textAreas)
        let inside: [CGRect] = good.map { $0.insetBy(dx: 12, dy: 8) }
        let after: [CGRect] = good + inside, before: [CGRect] = inside + good
        XCTAssertEqual(Set(Screenshot(image, scale: 2, borders: .on, text: after).detector.textAreas), alone)
        XCTAssertEqual(Set(Screenshot(image, scale: 2, borders: .on, text: before).detector.textAreas), alone)
    }

    // MARK: - Drags

    /// A drag around a paragraph snaps to the paragraph, whether lines pass through text or not.
    func testADragAroundAParagraphSnapsToIt() throws {
        let lines = scene.labels[1...4].map(\.rect)
        let paragraph = lines.dropFirst().reduce(lines[0]) { $0.union($1) }
        for (source, image, scale) in try images() {
            let before = Screenshot(image, scale: scale, borders: .on, text: nil).snap(paragraph.insetBy(dx: -6, dy: -6))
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
            // Up through the paragraph, a line at a time, then the card's inside edge. A line the
            // cursor's column passes in a gap between two words isn't a stop
            let up = shot.presses(.top, from: CGPoint(x: 180, y: 170))
            let nearest: Double = 170 - Double(label("with the account manager in copy.").maxY)
            let farthest: Double = 170 - Double(label("Invoices are sent on the first of the month").minY)
            let paragraph: ClosedRange<Double> = nearest...farthest
            XCTAssertEqual(Array(up.suffix(2)), ["145", "end"], "\(source), up: \(up)")
            let stops = up.dropLast(2).compactMap { Double($0) }
            XCTAssert(stops.count >= 2 && stops.count <= 4 && stops == stops.sorted(), "\(source), up: a stop a line, \(up)")
            XCTAssert(stops.allSatisfy(paragraph.contains), "\(source), up: every stop is in the paragraph, \(up)")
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
        let detector = Screenshot(scene.image(scale: 2), scale: 2, borders: .off, text: nil).detector
        let before = try XCTUnwrap(detector.moved(to: CGPoint(x: 375, y: 115))?.right?.distance)
        XCTAssert(before < 20, "no text known yet: the line stops at the first cell, read \(before)")
        detector.addText(scene.textAreas(scale: 2))
        XCTAssertEqual(detector.reread()?.right?.distance, 320)
        XCTAssertNil(Screenshot(scene.image(scale: 2), scale: 2, borders: .off, text: nil).detector.reread(), "nothing to read again before the first move")
    }
}
