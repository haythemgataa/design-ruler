import CoreGraphics
import Foundation
import ImageIO

/// Screenshots of the test scenes, captured from a real screen the way the app captures it.
/// `Fixtures/<scene>-<tag>.png` holds the capture's own pixels and color profile.
enum Fixture {
    /// How each capture was made: what drew the scene, and on which display.
    static var tags: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        let tags = names.filter { $0.hasSuffix(".png") }.compactMap { name -> String? in
            let stem = String(name.dropLast(4))
            return stem.firstIndex(of: "-").map { String(stem[stem.index(after: $0)...]) }
        }
        return Array(Set(tags)).sorted()
    }

    static func image(scene: String, tag: String) -> CGImage? {
        let url = directory.appendingPathComponent("\(scene)-\(tag).png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private static var directory: URL { Bundle.module.resourceURL!.appendingPathComponent("Fixtures") }
}
