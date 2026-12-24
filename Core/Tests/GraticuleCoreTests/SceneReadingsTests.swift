import XCTest
import GraticuleCore

/// Every hover and drag of every test scene, with Count 1px Borders on and off, on images
/// made four ways: drawn in code, dithered in code, and captured from a real screen twice.
/// Lines pass through text (the scene says where its text is); `TextTests` has text counting.
final class SceneReadingsTests: XCTestCase {
    /// Checks one image of a scene. `dithered`: its flat colors carry a wide-gamut capture's
    /// dither, so cases that need clean pixels are left out. `spread`: also read each hover at
    /// every half point up to that far around it, where the reading has to stay the same.
    private func check(_ scene: Scene, _ image: CGImage, scale: Int = 2, source: String, dithered: Bool = false,
                       spread: CGFloat = 0, file: StaticString = #filePath, line: UInt = #line) {
        if scene.needs.contains(.cleanPixels) && dithered { return }
        if scene.needs.contains(.retina) && scale < 2 { return }
        let offsets = stride(from: -spread, through: spread, by: 0.5).map { CGFloat($0) }
        for mode in Borders.allCases {
            let shot = Screenshot(scene, image, scale: scale, borders: mode)
            for probe in scene.probes {
                if probe.needs == .cleanPixels && dithered { continue }
                if probe.needs == .retina && scale < 2 { continue }
                // Off its middle row a pill is narrower, so only its middle is checked
                let around = probe.name.contains("pill") ? [CGFloat(0)] : offsets
                var wrong: [String] = []
                for dx in around { for dy in around {
                    let reading = shot.reading(at: CGPoint(x: probe.at.x + dx, y: probe.at.y + dy))
                    if !scene.accepts(reading, at: probe, mode) { wrong.append("\(reading?.description ?? "nothing") at \(dx), \(dy)") }
                } }
                XCTAssert(wrong.isEmpty, "\(source), \(scene.name), \(mode): \(probe.name) should read \(probe.expect[mode]!), read \(wrong.prefix(3).joined(separator: "; "))" + (wrong.count > 3 ? " and \(wrong.count - 3) more" : ""), file: file, line: line)
            }
            for drag in scene.drags {
                let snapped = shot.snap(drag.rect).map { Reading($0) }
                XCTAssertEqual(snapped, drag.expect[mode], "\(source), \(scene.name), \(mode): drag \(drag.name)", file: file, line: line)
            }
        }
    }

    func testScenesDrawnInCode() {
        for scene in Scene.all { check(scene, scene.image(scale: 2), source: "drawn at 2x", spread: 2) }
    }

    func testScenesDrawnAt1x() {
        for scene in Scene.all { check(scene, scene.image(scale: 1), scale: 1, source: "drawn at 1x") }
    }

    /// The dither a wide-gamut display's capture adds must not read as edges, nor hide real ones.
    func testDitheredScenes() {
        for scene in Scene.all {
            for seed in [UInt64(1), 2, 3] {
                check(scene, scene.image(scale: 2, dither: seed), source: "dithered, seed \(seed)", dithered: true, spread: seed == 1 ? 2 : 0)
            }
        }
    }

    /// Captured from the built-in (wide-gamut) display with the scene in a web view: flat colors
    /// come back flat, gradients come back dithered by WebKit.
    func testCapturesOfAWebView() throws {
        for scene in Scene.all {
            let image = try XCTUnwrap(Fixture.image(scene: scene.name, tag: "web-builtin"))
            check(scene, image, source: "web view capture", spread: 2)
        }
    }

    /// The same display with the scene drawn by an AppKit view: every color comes back dithered.
    func testCapturesOfAnAppKitView() throws {
        for scene in Scene.all {
            let image = try XCTUnwrap(Fixture.image(scene: scene.name, tag: "appkit-builtin"))
            check(scene, image, source: "AppKit view capture", dithered: true, spread: 2)
        }
    }
}
