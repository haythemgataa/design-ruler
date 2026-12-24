import XCTest
import GraticuleCore

/// What the detector costs: taking in a full-screen capture (once, at launch), one mouse move,
/// and reading a screen's ink (once, in the background).
/// Not a pass/fail test: run it with `SPEED=1 swift test -c release --package-path Core --filter SpeedReport`.
final class SpeedReport: XCTestCase {
    func testPrintSpeed() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SPEED"] != nil, "set SPEED=1 to print timings")
        // A capture the size of a 16-inch MacBook Pro's screen, tiled from a fixture so it carries
        // the display's own color profile, as a real capture does.
        let width = 3456, height = 2234
        for tag in Fixture.tags + ["code"] {
            let tile = tag == "code" ? Scene.cards.image(scale: 2) : Fixture.image(scene: "cards", tag: tag)!
            let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                space: tile.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            for y in stride(from: 0, to: height, by: tile.height) {
                for x in stride(from: 0, to: width, by: tile.width) {
                    ctx.draw(tile, in: CGRect(x: x, y: y, width: tile.width, height: tile.height))
                }
            }
            let image = ctx.makeImage()!
            var takeIn: [Double] = []
            var detector = EdgeDetector()
            for _ in 0..<5 {
                detector = EdgeDetector()
                let start = CFAbsoluteTimeGetCurrent()
                detector.applyCapture(cgImage: image, screenFrame: CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
                takeIn.append((CFAbsoluteTimeGetCurrent() - start) * 1000)
            }
            var generator = SystemRandomNumberGenerator()
            let points = (0..<5000).map { _ in
                CGPoint(x: CGFloat.random(in: 0..<1728, using: &generator), y: CGFloat.random(in: 0..<1117, using: &generator))
            }
            var line = "\(tag): take in a 3456×2234 capture \(takeIn.map { String(format: "%.0f", $0) }.joined(separator: " ")) ms;"
            for counting in [false, true] {
                detector.countsBorders = counting
                let start = CFAbsoluteTimeGetCurrent()
                for point in points { _ = detector.moved(to: point) }
                line += String(format: " one move (borders %@) %.1f µs", counting ? "on" : "off", (CFAbsoluteTimeGetCurrent() - start) * 1_000_000 / Double(points.count))
            }
            print(line)
        }

        // A screen full of text: the text scene tiled
        let scene = Scene.text
        let tile = Fixture.image(scene: scene.name, tag: "web-builtin") ?? scene.image(scale: 2)
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: tile.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        var boxes: [CGRect] = []
        for y in stride(from: 0, to: height, by: tile.height) {
            for x in stride(from: 0, to: width, by: tile.width) {
                // Bitmap contexts have their origin at the bottom left; the boxes count from the top
                ctx.draw(tile, in: CGRect(x: x, y: height - y - tile.height, width: tile.width, height: tile.height))
                boxes += scene.textAreas(scale: 2).map { $0.offsetBy(dx: CGFloat(x), dy: CGFloat(y)) }
            }
        }
        let detector = EdgeDetector()
        detector.applyCapture(cgImage: ctx.makeImage()!, screenFrame: CGRect(x: 0, y: 0, width: width / 2, height: height / 2))
        var generator = SystemRandomNumberGenerator()
        let points = (0..<5000).map { _ in
            CGPoint(x: CGFloat.random(in: 0..<1728, using: &generator), y: CGFloat.random(in: 0..<1117, using: &generator))
        }
        func oneMove() -> Double {
            let start = CFAbsoluteTimeGetCurrent()
            for point in points { _ = detector.moved(to: point) }
            return (CFAbsoluteTimeGetCurrent() - start) * 1_000_000 / Double(points.count)
        }
        var line = String(format: "text: one move before any ink is known %.1f µs;", oneMove())
        // What the app does off the main thread: read the capture's ink, then work out the mask,
        // first from the small marks alone and then with the finder's boxes
        var start = CFAbsoluteTimeGetCurrent()
        let ink = Ink(try XCTUnwrap(detector.pixels))
        line += String(format: " read the ink %.0f ms;", (CFAbsoluteTimeGetCurrent() - start) * 1000)
        start = CFAbsoluteTimeGetCurrent()
        let alone = ink.text(in: [])
        line += String(format: " its marks alone %.1f ms (%d areas);", (CFAbsoluteTimeGetCurrent() - start) * 1000, alone.areas.count)
        start = CFAbsoluteTimeGetCurrent()
        let mask = ink.text(in: boxes)
        line += String(format: " with %d boxes %.1f ms (%d areas);", boxes.count, (CFAbsoluteTimeGetCurrent() - start) * 1000, mask.areas.count)
        start = CFAbsoluteTimeGetCurrent()
        detector.setText(mask)
        line += String(format: " handed over in %.2f ms;", (CFAbsoluteTimeGetCurrent() - start) * 1000)
        line += String(format: " one move through text %.1f µs,", oneMove())
        detector.passesThroughText = false
        line += String(format: " with text counting %.1f µs", oneMove())
        print(line)
    }
}
