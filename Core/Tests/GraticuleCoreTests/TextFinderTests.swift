import XCTest
import GraticuleCore

/// Finding text with Vision. The scan's own tests never use it (its boxes can change with the
/// system): here it only has to put a box on every line of the text scene.
final class TextFinderTests: XCTestCase {
    func testTilesCoverTheCaptureAndOverlap() {
        // A MacBook Pro's screen and a 5K one take four tiles, a 1x Full HD screen one
        for (width, height, count) in [(3456, 2234, 4), (5120, 2880, 4), (1920, 1080, 1), (2560, 1440, 1), (6016, 3384, 6)] {
            let tiles = TextFinder.tiles(width: width, height: height)
            XCTAssertEqual(tiles.count, count, "\(width) × \(height)")
            let whole = CGRect(x: 0, y: 0, width: width, height: height)
            XCTAssertEqual(tiles.dropFirst().reduce(tiles[0]) { $0.union($1) }, whole)
            for tile in tiles {
                XCTAssert(whole.contains(tile) && tile.width <= 2600 + 160 && tile.height <= 1700 + 160, "\(tile)")
                XCTAssertEqual(tile, tile.integral, "on whole pixels")
            }
            // Neighbors share a band of 160 pixels, enough for a line of text to be whole in one of them
            for (index, tile) in tiles.enumerated() {
                if let next = tiles[(index + 1)...].first, next.minY == tile.minY {
                    XCTAssertEqual(tile.intersection(next).width, 160, "\(tile) and \(next)")
                }
            }
        }
        XCTAssert(TextFinder.tiles(width: 0, height: 100).isEmpty)
    }

    /// Every label of the text scene gets a box: over the label, and about as wide.
    func testEveryLineOfTheTextSceneIsFound() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no text model to run on the build machine")
        let scene = Scene.text
        let image = scene.image(scale: 2)
        // The first reading a program ever asks for takes the system most of a minute
        let boxes = await TextFinder.boxes(in: image, tile: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for (label, area) in zip(scene.labels, scene.textAreas(scale: 2)) {
            let over = boxes.filter { area.insetBy(dx: -8, dy: -8).contains($0) }
            let widest = over.map(\.width).max() ?? 0
            // The label's box has 2 points to spare at each end
            XCTAssert(widest > (area.width - 8) * 0.9, "\(label.text): the widest box inside \(area) is \(widest) wide, of \(over.count)")
        }
    }

    /// With those boxes the scene reads as it should: lines pass through its text.
    func testTheSceneReadsRightWithTheBoxesFound() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no text model to run on the build machine")
        let scene = Scene.text
        let image = scene.image(scale: 2)
        let boxes = await TextFinder.boxes(in: image, tile: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for mode in Borders.allCases {
            let shot = Screenshot(image, scale: 2, borders: mode, text: boxes)
            for probe in scene.probes {
                let reading = shot.reading(at: probe.at)
                XCTAssert(scene.accepts(reading, at: probe, mode), "\(mode): \(probe.name) read \(reading?.description ?? "nothing")")
            }
        }
    }

    /// Other writing is found too, which takes Vision's language detection: by default it only
    /// boxes Latin, Cyrillic and Greek letters. (It has no Hebrew.)
    func testOtherWritingIsFound() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no text model to run on the build machine")
        let lines = ["تُرسل الفواتير في اليوم الأول من كل شهر", "发票在每月的第一天发送并在三十天内到期", "請求書は毎月一日に送付されます",
                     "청구서는 매월 1일에 발송됩니다", "Счета отправляются первого числа месяца", "ใบแจ้งหนี้จะถูกส่งในวันแรกของเดือน"]
        let pitch = 88
        let context = try XCTUnwrap(CGContext(data: nil, width: 1200, height: pitch * lines.count + 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let font = try XCTUnwrap(CTFontCreateUIFontForLanguage(.system, 28, nil))     // 14 points on a Retina screen
        var rows: [CGRect] = []     // top-left origin
        for (index, text) in lines.enumerated() {
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, [kCTFontAttributeName: font] as CFDictionary)!)
            let top = 20 + index * pitch
            context.textPosition = CGPoint(x: 60, y: context.height - top - 56)
            CTLineDraw(line, context)
            rows.append(CGRect(x: 60, y: CGFloat(top), width: CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil)), height: CGFloat(pitch)))
        }
        let image = try XCTUnwrap(context.makeImage())
        let boxes = await TextFinder.boxes(in: image, tile: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        for (text, row) in zip(lines, rows) {
            let widest = boxes.filter { row.contains(CGPoint(x: $0.midX, y: $0.midY)) }.map(\.width).max() ?? 0
            XCTAssert(widest > row.width * 0.8, "\(text): the widest box on its row is \(widest) of \(row.width)")
        }
    }

    private func capture(_ image: CGImage) throws -> (image: CGImage, pixels: Pixels) {
        let frame = CGRect(x: 0, y: 0, width: image.width / 2, height: image.height / 2)
        return (image, try XCTUnwrap(ColorMap(capture: image, screenFrame: frame)).pixels)
    }

    func testFindHandsOverEachCapturesMaskOnTheMainThread() async throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no text model to run on the build machine")
        let captures = [try capture(Scene.text.image(scale: 2)), try capture(Scene.cards.image(scale: 2))]
        let got = Collected()
        await TextFinder.find(in: captures) { capture, mask in
            XCTAssert(Thread.isMainThread)
            got.add(capture, mask.areas.count)
        }.finished()
        XCTAssert(got.counts[0, default: 0] >= Scene.text.labels.count, "an area for each of the text scene's lines: \(got.counts)")
        XCTAssertEqual(got.counts[1], 0, "the cards scene has no text and no icons")
    }

    func testNothingIsHandedOverAfterCancelling() async throws {
        let got = Collected()
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no text model to run on the build machine")
        let search = TextFinder.find(in: [try capture(Scene.text.image(scale: 2))]) { capture, mask in got.add(capture, mask.areas.count) }
        search.cancel()
        await search.finished()
        XCTAssert(got.counts.isEmpty)
    }
}

/// Counts of areas by capture, filled in on the main thread.
private final class Collected: @unchecked Sendable {
    private(set) var counts: [Int: Int] = [:]
    func add(_ capture: Int, _ count: Int) { counts[capture, default: 0] += count }
}
