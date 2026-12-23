import SwiftUI

/// A command's icon: the loupe's ring with a ruled bar (Measure) or two crossing guides (Alignment
/// Guides), in white on a blueprint tile. Drawn, so it's sharp at any size and needs no assets.
struct CommandGlyph: View {
    let command: Command
    let size: CGFloat

    init(_ command: Command, size: CGFloat) {
        self.command = command
        self.size = size
    }

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
            .fill(LinearGradient(colors: [Color(.sRGB, red: 0.29, green: 0.59, blue: 0.93),
                                          Color(.sRGB, red: 0.12, green: 0.25, blue: 0.61)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay {
                Reticle(command: command)
                    .stroke(.white, style: StrokeStyle(lineWidth: size * 0.048, lineCap: .round, lineJoin: .round))
                    .padding(size * 0.1625)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)  // always next to the command's name
    }
}

/// The glyphs' lines, on a 24-unit grid.
private struct Reticle: Shape {
    let command: Command

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addEllipse(in: CGRect(x: 2.75, y: 2.75, width: 18.5, height: 18.5))
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            path.move(to: CGPoint(x: x1, y: y1))
            path.addLine(to: CGPoint(x: x2, y: y2))
        }
        switch command {
        case .measure:
            // A ruled bar: tall ends, a middle mark and two short ones
            line(7, 14, 17, 14)
            for (x, top) in [(7, 10), (9.5, 12), (12, 10.8), (14.5, 12), (17, 10)] as [(CGFloat, CGFloat)] {
                line(x, 14, x, top)
            }
        case .alignmentGuides:
            // Two guides crossing off-center, running past the ring
            line(9, 0.8, 9, 23.2)
            line(0.8, 14.5, 23.2, 14.5)
        }
        return path.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / 24, y: rect.height / 24))
    }
}
