import XCTest
import GraticuleCore

/// A capture is read as its own bytes, whatever their layout or color space.
final class CaptureBytesTests: XCTestCase {
    private let scene = Scene.cards

    /// The scene's pixels redrawn in another layout, tagged with `space` without converting them.
    private func image(_ source: CGImage, bitmapInfo: UInt32, bitsPerComponent: Int = 8, space: CGColorSpace? = nil) throws -> CGImage {
        let sRGB = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: source.width, height: source.height, bitsPerComponent: bitsPerComponent,
                                              bytesPerRow: 0, space: sRGB, bitmapInfo: bitmapInfo))
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        let drawn = try XCTUnwrap(context.makeImage())
        return space.flatMap { drawn.copy(colorSpace: $0) } ?? drawn
    }

    private func assertReadsRight(_ image: CGImage, _ what: String, dithered: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let shot = Screenshot(image, scale: 2, borders: .smart)
        for probe in scene.probes where !(dithered && probe.needs == .cleanPixels) {
            XCTAssertEqual(shot.reading(at: probe.at), probe.expect[.smart], "\(what): \(probe.name)", file: file, line: line)
        }
    }

    func testEveryPixelLayoutReadsTheSame() throws {
        let source = scene.image(scale: 2)
        let little = CGBitmapInfo.byteOrder32Little.rawValue
        // BGRA is what ScreenCaptureKit returns; the others are what image files decode to
        try assertReadsRight(image(source, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | little), "BGRA")
        try assertReadsRight(image(source, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue), "ARGB")
        try assertReadsRight(image(source, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), "RGBA")
        try assertReadsRight(image(source, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | little), "ABGR")
    }

    func testADeeperImageIsRedrawn() throws {
        let deep = try image(scene.image(scale: 2), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue, bitsPerComponent: 16)
        XCTAssertEqual(deep.bitsPerComponent, 16)
        assertReadsRight(deep, "16 bits per channel")
    }

    /// A wide-gamut display's capture is in that display's color space and dithered by a level.
    /// Converting it to sRGB spreads the dither of a saturated color to 4 levels and more, which
    /// reads as edges inside solid shapes. The bytes have to be compared as they are.
    func testAWideGamutCaptureIsNotConverted() throws {
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let little = CGBitmapInfo.byteOrder32Little.rawValue
        let capture = try image(scene.image(scale: 2, dither: 7), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | little, space: p3)
        XCTAssertEqual(capture.colorSpace?.name, CGColorSpace.displayP3)
        assertReadsRight(capture, "dithered Display P3 capture", dithered: true)
    }

    func testAnEmptyCaptureGivesNoEdges() {
        let detector = EdgeDetector()
        XCTAssertNil(detector.moved(to: CGPoint(x: 10, y: 10)))
        XCTAssertNil(detector.snap(CGRect(x: 0, y: 0, width: 50, height: 50)))
    }
}
