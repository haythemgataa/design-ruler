import XCTest
import IOSurface
import GraticuleCore

/// The lens's glass, drawn on the GPU: its flat middle shows the screenshot's pixels exactly,
/// enlarged around the pixel it is on. Skipped where there is no GPU to draw with.
final class LensGlassTests: XCTestCase {
    private func renderer(for image: CGImage) throws -> LensRenderer {
        let ready = expectation(description: "the renderer is made")
        var made: LensRenderer?
        LensRenderer.make(for: image, scale: 2) { made = $0; ready.fulfill() }
        wait(for: [ready], timeout: 20)
        return try XCTUnwrap(made, "no GPU here")
    }

    /// One pixel of a surface as (blue, green, red, alpha).
    private func pixel(_ surface: IOSurface, _ x: Int, _ y: Int) -> [UInt8] {
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let p = surface.baseAddress.advanced(by: y * surface.bytesPerRow + x * 4).assumingMemoryBound(to: UInt8.self)
        return [p[0], p[1], p[2], p[3]]
    }

    func testTheFlatMiddleShowsTheScreenshotsPixelsExactly() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no display GPU on the build machine")
        let image = Scene.cards.image(scale: 2)
        let glass = try renderer(for: image)
        // On the solid button's top-right corner: pixel (247, 304) is the button's last column and
        // first row, so one pixel right or up is the white card
        let lens = Lens(zoom: 4, pixel: (247, 304), screenHeight: Scene.cards.size.height, scale: 2)
        let surface = try XCTUnwrap(glass.draw(lens, pixel: (247, 304)))
        let middle = glass.pixelSide / 2
        let blue: [UInt8] = [237, 122, 64, 255], white: [UInt8] = [255, 255, 255, 255]

        // The measured pixel covers 4 × 4 pixels around the lens's middle
        for (dx, dy) in [(-2, -2), (1, -2), (-2, 1), (1, 1)] {
            XCTAssertEqual(pixel(surface, middle + dx, middle + dy), blue, "inside the measured pixel at \(dx), \(dy)")
        }
        XCTAssertEqual(pixel(surface, middle + 2, middle), white, "one screenshot pixel to the right is the card")
        XCTAssertEqual(pixel(surface, middle, middle - 3), white, "one screenshot pixel up is the card")
        XCTAssertEqual(pixel(surface, middle - 3, middle), blue, "one to the left is still the button")
        XCTAssertEqual(pixel(surface, middle - 4 * 20, middle + 4 * 10), blue, "20 pixels left and 10 down, 4 times as far")

        // Nothing is drawn outside the lens
        XCTAssertEqual(pixel(surface, 0, 0)[3], 0)
        let outside = middle + Int(lens.radius * 2) + 3
        if outside < glass.pixelSide { XCTAssertEqual(pixel(surface, outside, middle)[3], 0) }
        // ...and its edge is opaque
        XCTAssertEqual(pixel(surface, middle + Int(lens.radius * 2) - 6, middle)[3], 255)
    }

    func testDrawingIsFastEnoughForEveryMouseMove() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["CI"] != nil, "no display GPU on the build machine")
        let glass = try renderer(for: Scene.cards.image(scale: 2))
        var slowest = 0.0
        for step in 0..<60 {
            let lens = Lens(zoom: 16, pixel: (200 + step, 300), screenHeight: Scene.cards.size.height, scale: 2)
            let start = CFAbsoluteTimeGetCurrent()
            XCTAssertNotNil(glass.draw(lens, pixel: (200 + step, 300)))
            if step > 0 { slowest = max(slowest, CFAbsoluteTimeGetCurrent() - start) }
        }
        XCTAssertLessThan(slowest, 0.008, "a draw at the largest size took \(slowest * 1000) ms")
    }
}
