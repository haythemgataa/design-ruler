import XCTest
import GraticuleCore

/// Where each arrow-key press takes a line: from every hover case, the distance to the edge in
/// each direction after 0, 1, 2… presses, until the line runs to the screen's edge.
/// Not a pass/fail test: run it with `SKIPS=/path/to/skips.tsv swift test --package-path Core --filter SkipsReport`.
final class SkipsReport: XCTestCase {
    func testWriteSkips() throws {
        guard let path = ProcessInfo.processInfo.environment["SKIPS"] else {
            throw XCTSkip("set SKIPS to a file path to write the table")
        }
        var lines: [String] = []
        for scene in Scene.all {
            for mode in Borders.allCases {
                let shot = Screenshot(scene, scene.image(scale: 2), scale: 2, borders: mode)
                for probe in scene.probes {
                    for (name, direction) in [("left", EdgeDetector.Direction.left), ("right", .right), ("up", .top), ("down", .bottom)] {
                        lines.append("\(scene.name)\t\(probe.name)\t\(mode.rawValue)\t\(name)\t" + shot.presses(direction, from: probe.at).joined(separator: " "))
                    }
                }
            }
        }
        try (lines.joined(separator: "\n") + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}

extension Screenshot {
    /// The distance to the edge in `direction` from `point`, then after each arrow press, ending
    /// with "end" once the line runs to the screen's edge. A counted border is marked "+".
    func presses(_ direction: EdgeDetector.Direction, from point: CGPoint, limit: Int = 12) -> [String] {
        func show(_ hit: EdgeHit?) -> String {
            guard let hit else { return "end" }
            let text = hit.distance == hit.distance.rounded() ? "\(Int(hit.distance))" : "\(hit.distance)"
            return hit.borderAbsorbed ? text + "+" : text
        }
        var edges = detector.moved(to: point)
        var out = [show(edges?.edge(direction))]
        while out.count < limit, out.last != "end" {
            edges = detector.incrementSkip(direction)
            guard let edges else { break }
            out.append(show(edges.edge(direction)))
        }
        return out
    }
}
