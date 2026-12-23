import CoreGraphics
import GraticuleCore

/// One screenshot as Measure sees it: an `EdgeDetector` over an image that stands for a whole
/// screen at the origin. Readings come out as the W × H pill shows them.
struct Screenshot {
    let detector = EdgeDetector()
    let size: CGSize    // points

    init(_ image: CGImage, scale: Int, borders: Borders) {
        size = CGSize(width: image.width / scale, height: image.height / scale)
        switch borders {
        case .never: detector.correctionMode = .none
        case .always: detector.correctionMode = .include
        case .smart: detector.correctionMode = .smart
        }
        detector.applyCapture(cgImage: image, screenFrame: CGRect(origin: .zero, size: size))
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
