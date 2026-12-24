import XCTest
import GraticuleCore

/// Writes the detector's readings beside the right ones, for every scene, mode and image source,
/// as tab-separated text. Not a pass/fail test: run it with
/// `READINGS=/path/to/readings.tsv swift test --package-path Core --filter ReadingsReport`.
final class ReadingsReport: XCTestCase {
    func testPrintReadings() throws {
        guard let path = ProcessInfo.processInfo.environment["READINGS"] else {
            throw XCTSkip("set READINGS to a file path to write the table")
        }
        var lines: [String] = []
        func print(_ line: String) { lines.append(line) }
        defer { try? (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8) }
        var sources: [(String, (Scene) -> (CGImage, Int)?)] = [
            ("code@2x", { ($0.image(scale: 2), 2) }),
            ("code@1x", { ($0.image(scale: 1), 1) }),
        ]
        for tag in Fixture.tags {
            sources.append((tag, { scene in Fixture.image(scene: scene.name, tag: tag).map { ($0, 2) } }))
        }
        print("kind\tscene\tname\ttopic\tmode\texpected\t" + sources.map(\.0).joined(separator: "\t") + "\twhere")
        for scene in Scene.all {
            for mode in Borders.allCases {
                let shots = sources.map { $0.1(scene).map { Screenshot(scene, $0.0, scale: $0.1, borders: mode) } }
                for probe in scene.probes {
                    let got = shots.map { $0?.reading(at: probe.at).map(\.description) ?? "-" }
                    print("hover\t\(scene.name)\t\(probe.name)\t\(probe.topic.rawValue)\t\(mode.rawValue)\t\(probe.expect[mode]!)\t" + got.joined(separator: "\t") + "\t\(probe.at.x),\(probe.at.y)")
                }
                for drag in scene.drags {
                    let got = shots.map { shot -> String in
                        guard let shot else { return "-" }
                        return shot.snap(drag.rect).map { Reading($0).description } ?? "no snap"
                    }
                    print("drag\t\(scene.name)\t\(drag.name)\t\(drag.topic.rawValue)\t\(mode.rawValue)\t\(drag.expect[mode]!)\t" + got.joined(separator: "\t") + "\t\(drag.rect.minX),\(drag.rect.minY),\(drag.rect.width),\(drag.rect.height)")
                }
            }
        }
    }
}
