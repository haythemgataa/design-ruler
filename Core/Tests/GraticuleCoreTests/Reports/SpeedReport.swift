import XCTest
import GraticuleCore

/// What the detector costs: taking in a full-screen capture (once, at launch) and one mouse move.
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
    }
}
