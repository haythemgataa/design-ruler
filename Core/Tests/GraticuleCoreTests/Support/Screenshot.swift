import CoreGraphics
import GraticuleCore

/// One screenshot as Measure sees it: an `EdgeDetector` over an image that stands for a whole
/// screen at the origin. Readings come out as the W × H pill shows them.
struct Screenshot {
    let detector = EdgeDetector()
    let size: CGSize    // points

    /// `text`: where the image's text is, in its pixels, as a text finder would hand it over.
    /// `textCounts`: lines stop at it (the T key) instead of passing through.
    init(_ image: CGImage, scale: Int, borders: Borders, text: [CGRect] = [], textCounts: Bool = false) {
        size = CGSize(width: image.width / scale, height: image.height / scale)
        detector.countsBorders = borders == .on
        detector.passesThroughText = !textCounts
        detector.applyCapture(cgImage: image, screenFrame: CGRect(origin: .zero, size: size))
        detector.addText(text)
    }

    /// A scene's image with the scene's own text boxes: never Vision's, which can change with the system.
    init(_ scene: Scene, _ image: CGImage, scale: Int, borders: Borders, textCounts: Bool = false) {
        self.init(image, scale: scale, borders: borders, text: scene.textAreas(scale: scale), textCounts: textCounts)
    }

    /// The reading with the cursor at `point`, in the capture's coordinates (top-left origin).
    func reading(at point: CGPoint) -> Reading? {
        detector.moved(to: point).map { reading($0) }
    }

    /// W × H as `CrosshairView.update` works it out: a missing edge counts to the screen's edge,
    /// from the corner of the cursor's pixel like every other distance.
    func reading(_ edges: DirectionalEdges) -> Reading {
        let left = edges.left?.distance ?? edges.origin.x
        let right = edges.right?.distance ?? (size.width - edges.origin.x)
        let top = edges.top?.distance ?? edges.origin.y
        let bottom = edges.bottom?.distance ?? (size.height - edges.origin.y)
        return Reading(Int(left + right), Int(top + bottom))
    }

    /// The rect a drag over `rect` snaps to. Nil when the snap fails (the selection shakes and goes away).
    func snap(_ rect: CGRect) -> CGRect? {
        detector.snap(rect)
    }
}

extension Reading {
    init(_ rect: CGRect) { self.init(Int(rect.width), Int(rect.height)) }
}

extension Scene {
    /// Whether `reading` is right for hovering at `probe`. It has to be exact, except along a line
    /// that stops at text (text counts, or sits on a gradient): where it stops is up to the
    /// letters, so that side only has to come out short of the box the text sits in.
    func accepts(_ reading: Reading?, at probe: Probe, _ mode: Borders, textCounts: Bool = false) -> Bool {
        guard let reading, let want = probe.expect[mode] else { return false }
        let stops = textCounts || probe.textStays
        // With the cursor on a letter and text counting, the lines not said to be blocked may be or not
        let onText = textCounts && labels.contains { $0.rect.contains(probe.at) }
        func right(_ got: Int, _ want: Int, blocked: Bool) -> Bool {
            if stops && blocked { return got > 0 && got < want }
            return onText || got == want
        }
        return right(reading.w, want.w, blocked: probe.textAcross) && right(reading.h, want.h, blocked: probe.textDown)
    }
}
