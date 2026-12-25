import AppKit
import QuartzCore

/// The sides of the lens where a line runs from its middle to the rim.
package struct RimArms: Equatable {
    package var left = false, right = false, up = false, down = false
    package init(left: Bool = false, right: Bool = false, up: Bool = false, down: Bool = false) {
        (self.left, self.right, self.up, self.down) = (left, right, up, down)
    }
}

/// The zoom lens on screen: its shadow, the glass, and the two groups a tool draws its marks in.
/// `OverlayWindow` owns one, puts it in the window and moves it with the cursor.
package final class ZoomLens {
    package let root = CALayer()
    /// A tool's marks over the glass, in white, placed with `Lens.path` (or `shown` and `reach`), so they
    /// meet the lines outside at the rim. Clipped to the lens and blended as one group by difference,
    /// so crossing lines don't cancel out.
    package let marks = CALayer()
    /// The same without the blend, for marks that have a color of their own.
    package let colors = CALayer()

    private let shadow = CALayer()
    /// Enlarged pixels with no glass: what shows until the renderer is ready, or if there is none.
    private let plain = CALayer()
    private let plainImage = CALayer()
    private let glass = CALayer()

    private var renderer: LensRenderer?
    private var isMakingRenderer = false
    private let screenshot: CGImage?
    private let screenSize: CGSize
    private let scale: CGFloat

    /// Where the tool's lines run to the rim: the ring of ticks leaves room for them.
    package var arms = RimArms() {
        didSet { if arms != oldValue, !root.isHidden { needsDrawing?() } }
    }

    /// Asks for the lens to be drawn again as it is: the glass became available, or `arms` changed.
    package var needsDrawing: (() -> Void)?

    package init(screenshot: CGImage?, screenSize: CGSize, scale: CGFloat) {
        self.screenshot = screenshot
        self.screenSize = screenSize
        self.scale = scale
        root.frame = CGRect(origin: .zero, size: screenSize)
        root.isHidden = true

        shadow.shadowColor = .black
        plain.masksToBounds = true
        plainImage.contents = screenshot
        plainImage.bounds = CGRect(origin: .zero, size: screenSize)
        plainImage.magnificationFilter = .nearest
        plain.addSublayer(plainImage)
        glass.magnificationFilter = .nearest
        marks.compositingFilter = BlendMode.difference
        for layer in [shadow, plain, glass, marks, colors] {
            layer.contentsScale = scale
            root.addSublayer(layer)
        }
        for group in [marks, colors] { group.masksToBounds = true }

        // The shader compiles now, in the background. The screenshot only goes to the GPU when
        // the lens first opens: most sessions never zoom, and it is a screen's worth of memory
        LensRenderer.warmUp()
    }

    /// Start making the glass for this screen, the first time the lens opens.
    private func makeRenderer() {
        guard renderer == nil, !isMakingRenderer, let screenshot else { return }
        isMakingRenderer = true
        LensRenderer.make(for: screenshot, scale: scale) { [weak self] renderer in
            guard let self, self.isMakingRenderer else { return }
            self.isMakingRenderer = false
            self.renderer = renderer
            if renderer != nil { self.needsDrawing?() }
        }
    }

    /// Let go of the GPU's copy of the screenshot. Called when the lens closes for good (the
    /// session ends, or the cursor leaves for another screen); opening it again makes a new one.
    package func releaseGlass() {
        renderer = nil
        isMakingRenderer = false
        glass.contents = nil
    }

    /// Show the lens for this frame. Call inside `CATransaction.instant`.
    package func show(_ lens: Lens) {
        let radius = lens.radius
        guard lens.isOpen, radius >= 0.5 else {
            hide()
            return
        }
        root.isHidden = false
        makeRenderer()
        let middle = lens.middle

        shadow.shadowPath = CGPath(ellipseIn: CGRect(x: middle.x - radius + 1, y: middle.y - radius + 1,
                                                     width: radius * 2 - 2, height: radius * 2 - 2), transform: nil)
        shadow.shadowOpacity = LensLook.shadowOpacity * Float(lens.opening)
        shadow.shadowRadius = (16 + radius * 0.18) / 2
        shadow.shadowOffset = CGSize(width: 0, height: -(6 + radius * 0.06))

        if let renderer, let surface = renderer.draw(lens, arms: arms) {
            let side = renderer.side
            glass.frame = CGRect(x: middle.x - side / 2, y: middle.y - side / 2, width: side, height: side)
            glass.contents = surface
            glass.isHidden = false
            plain.isHidden = true
        } else {
            plain.frame = CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)
            plain.cornerRadius = radius
            plainImage.anchorPoint = CGPoint(x: lens.focus.x / screenSize.width, y: lens.focus.y / screenSize.height)
            plainImage.position = CGPoint(x: radius, y: radius)
            plainImage.transform = CATransform3DMakeScale(lens.zoom, lens.zoom, 1)
            plain.isHidden = false
            glass.isHidden = true
        }

        // The mark groups cover the lens, with the window's own coordinates inside them
        for group in [marks, colors] {
            group.bounds = CGRect(x: middle.x - radius, y: middle.y - radius, width: radius * 2, height: radius * 2)
            group.position = middle
            group.cornerRadius = radius
        }
    }

    package func hide() {
        root.isHidden = true
    }
}
