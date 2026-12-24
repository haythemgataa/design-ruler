import AppKit
import QuartzCore

/// The zoom lens on screen: its shadow, the glass, the two groups a tool draws its marks in, and
/// the zoom's level under it. `OverlayWindow` owns one and moves it with the cursor.
package final class ZoomLens {
    /// Add this above everything the lens should cover.
    package let root = CALayer()
    /// A tool's marks over the glass, in white, placed with `Lens.shown`. Clipped to the lens's
    /// flat middle and blended as one group by difference, so crossing lines don't cancel out.
    package let marks = CALayer()
    /// The same without the blend, for marks that have a color of their own.
    package let colors = CALayer()

    private let shadow = CALayer()
    /// Enlarged pixels with no glass: what shows until the renderer is ready, or if there is none.
    private let plain = CALayer()
    private let plainImage = CALayer()
    private let glass = CALayer()
    private let labelBackground = CAShapeLayer()
    private let labelText = CATextLayer()

    private var renderer: LensRenderer?
    private var isMakingRenderer = false
    private let screenshot: CGImage?
    private let screenSize: CGSize
    private let scale: CGFloat
    private var labelShown = ""
    private var labelTextSize = CGSize.zero

    /// Called when the glass becomes available, to redraw a lens that is already open.
    package var onReady: (() -> Void)?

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
        labelBackground.fillColor = DesignTokens.Pill.backgroundColor
        labelText.alignmentMode = .center
        labelText.truncationMode = .none
        for layer in [shadow, plain, glass, marks, colors, labelBackground, labelText] {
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
            if renderer != nil { self.onReady?() }
        }
    }

    /// Let go of the GPU's copy of the screenshot. Called when the lens closes for good (the
    /// session ends, or the cursor leaves for another screen); opening it again makes a new one.
    package func releaseGlass() {
        renderer = nil
        isMakingRenderer = false
        glass.contents = nil
    }

    /// Show the lens for this frame. `pixel` is the screenshot pixel under the cursor, counted from
    /// the top left. Call inside `CATransaction.instant`.
    package func show(_ lens: Lens, pixel: (x: Int, y: Int)) {
        let radius = lens.radius
        guard lens.isOpen, radius >= 0.5 else {
            root.isHidden = true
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

        if let renderer, let surface = renderer.draw(lens, pixel: pixel) {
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

        // The mark groups cover the flat middle, with the window's own coordinates inside them
        let flat = max(lens.flatRadius - 1, 0)
        for group in [marks, colors] {
            group.bounds = CGRect(x: middle.x - flat, y: middle.y - flat, width: flat * 2, height: flat * 2)
            group.position = middle
            group.cornerRadius = flat
        }

        layoutLabel(lens)
    }

    package func hide() {
        root.isHidden = true
    }

    /// The zoom under the lens: "×4", "×2.5".
    private func layoutLabel(_ lens: Lens) {
        let shownZoom = lens.zoom >= 10 ? lens.zoom.rounded() : (lens.zoom * 10).rounded() / 10
        let text = shownZoom == shownZoom.rounded() ? "×\(Int(shownZoom))" : "×\(shownZoom)"
        let opacity = Float(min(max((lens.opening - 0.6) / 0.4, 0), 1))
        labelBackground.opacity = opacity
        labelText.opacity = opacity
        guard opacity > 0 else { return }
        if text != labelShown {
            labelShown = text
            let string = NSAttributedString(string: text, attributes: [
                .font: PillRenderer.makeDesignFont(size: 11),
                .foregroundColor: NSColor.white,
                .kern: DesignTokens.Pill.kerning,
            ])
            labelText.string = string
            labelTextSize = string.size()       // measured once per text: the lens moves far more often than its level changes
            labelBackground.path = PillRenderer.squirclePath(
                rect: CGRect(x: 0, y: 0, width: ceil(labelTextSize.width) + 14, height: 18), radius: 6)
        }
        let textSize = labelTextSize
        let size = CGSize(width: ceil(textSize.width) + 14, height: 18)
        let y = max(lens.middle.y - lens.radius - 14 - size.height / 2, 4)
        let frame = CGRect(x: (lens.middle.x - size.width / 2).rounded(), y: y.rounded(), width: size.width, height: size.height)
        labelBackground.frame = frame
        let textHeight = ceil(textSize.height)
        labelText.frame = CGRect(x: frame.minX, y: (frame.minY + (size.height - textHeight) / 2).rounded(), width: size.width, height: textHeight)
    }
}
