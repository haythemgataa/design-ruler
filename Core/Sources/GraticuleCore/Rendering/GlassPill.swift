import AppKit
import QuartzCore

/// A pill of Liquid Glass: a plate for each thing it says, side by side. A size has two, W and H, and
/// one more in front while the zoom lens is open. Dark and clear, so its white text reads on any page.
///
/// It is a view, because the system's glass only comes as one, but it is moved by its layer
/// (`move`): moving the view takes 10 to 15% of a CPU at 70 moves a second, its layer under 3%.
///
/// Its plates are one piece of glass as long as they are close: `split` starts as a drop that
/// stretches, necks and parts into them, and changing what the pill says flows from one shape into
/// the other.
package final class GlassPill: NSView {
    package enum Content: Equatable {
        /// With the lens open, its zoom comes first.
        case size(width: Int, height: Int, zoom: CGFloat? = nil)
        case position(axis: String, value: Int, zoom: CGFloat? = nil)
        /// What a click will do: "Remove", "Clear". Red.
        case action(String)
    }

    /// Each plate says the same kind of thing all the time, so the pill can flow from one shape to
    /// another: the zoom, the main thing (a width, a position, an action), and a height.
    private enum Slot: Int, CaseIterable { case zoom, main, height }

    /// What stays in place when the pill gets longer or shorter.
    package enum Anchor { case middle, start }

    /// One plate's text and the room around it.
    private struct Part {
        let text: NSAttributedString
        let textSize: CGSize
        let left: CGFloat, right: CGFloat
        var width: CGFloat { left + textSize.width + right }

        init(_ text: NSAttributedString, size: CGSize? = nil, left: CGFloat, right: CGFloat) {
            let size = size ?? text.size()
            (self.text, self.left, self.right) = (text, left, right)
            textSize = CGSize(width: ceil(size.width), height: ceil(size.height))
        }

        init(_ label: String, _ value: Int, left: CGFloat, right: CGFloat) {
            self.init(PillRenderer.labeled(label, value), size: PillRenderer.labeledSize(label), left: left, right: right)
        }

        init(zoom: CGFloat, left: CGFloat, right: CGFloat) {
            self.init(PillRenderer.zoom(zoom), size: PillRenderer.zoomSize, left: left, right: right)
        }
    }

    private final class Plate {
        let glass = NSGlassEffectView()
        let text = CATextLayer()
        private let content = NSView()

        init() {
            glass.style = .clear
            glass.cornerRadius = DesignTokens.Pill.cornerRadius
            glass.appearance = NSAppearance(named: .darkAqua)
            content.wantsLayer = true
            content.layer?.addSublayer(text)
            text.truncationMode = .none
            text.allowsFontSubpixelQuantization = true
            glass.contentView = content
        }

        var frame: CGRect = .zero {
            didSet { if frame != oldValue { glass.frame = frame } }
        }
    }

    /// AppKit puts a view's layer back where the view is whenever it lays the view out. This one
    /// stays where `offset` says.
    private final class MovedLayer: CALayer {
        var offset = CATransform3DIdentity {
            didSet { super.transform = offset }
        }
        override var transform: CATransform3D {
            get { super.transform }
            set { super.transform = offset }
        }
    }

    /// Room around the plates, for a split that swings a little past its rest.
    private static let margin: CGFloat = 32
    /// How near two plates have to be to join, while they morph. At rest they never do.
    private static let reach: CGFloat = 16

    private let container = NSGlassEffectContainerView()
    private let plates = Slot.allCases.map { _ in Plate() }
    private var content: Content?
    /// Where each plate is at rest; nil for one the pill has no use for now.
    private var rest: [CGRect?] = []

    /// How large the pill is at rest.
    package private(set) var size = CGSize.zero

    override package init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        let holder = NSView()
        for plate in plates { holder.addSubview(plate.glass) }
        container.contentView = holder
        addSubview(container)
        isHidden = true
    }

    package required init?(coder: NSCoder) { fatalError("not from a nib") }

    override package func makeBackingLayer() -> CALayer { MovedLayer() }
    override package func hitTest(_ point: NSPoint) -> NSView? { nil }

    override package func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let scale = window?.backingScaleFactor else { return }
        for plate in plates { plate.text.contentsScale = scale }
    }

    override package func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        for plate in plates { plate.text.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    // MARK: - What it says

    /// Say something else. `morphs` flows into the new shape if it has other plates, with `anchor`
    /// staying in place: the caller moves the pill to match.
    package func show(_ content: Content, morphs: Bool = false, anchor: Anchor = .middle) {
        guard content != self.content else { return }
        let old = rest, oldSize = size
        func isAction(_ content: Content?) -> Bool { if case .action = content { true } else { false } }
        // A plate that goes on saying the same kind of thing stays readable on its way
        let keepsText = isAction(content) == isAction(self.content)
        self.content = content
        let parts = Self.parts(of: content)
        size = Self.size(of: parts)
        var x: CGFloat = 0
        rest = parts.map { part in
            guard let part else { return nil }
            defer { x += part.width + DesignTokens.Pill.sectionGap }
            return CGRect(x: x, y: 0, width: part.width, height: size.height)
        }

        CATransaction.instant {
            let tint = isAction(content) ? DesignTokens.Pill.glassRed : DesignTokens.Pill.glassTint
            for (plate, part) in zip(plates, parts) {
                if plate.glass.tintColor != tint { plate.glass.tintColor = tint }
                plate.text.string = part?.text
                guard let part else { continue }
                let text = part.textSize
                plate.text.frame = CGRect(x: part.left, y: ((size.height - text.height) / 2).rounded(), width: text.width, height: text.height)
            }
        }

        let samePlates = !old.isEmpty && zip(old, rest).allSatisfy { ($0 == nil) == ($1 == nil) }
        if morphs, !old.isEmpty, !samePlates, !isHidden, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let shift = anchor == .middle ? (size.width - oldSize.width) / 2 : 0
            // From where the plates are now, which is on their way if they were already moving
            let from = morph == nil ? Self.stacked(old) : plates.map { $0.frame.offsetBy(dx: -Self.margin, dy: 0) }
            run(Morph(from: from.map { $0.offsetBy(dx: shift, dy: 0) }, to: Self.stacked(rest),
                      spread: Self.spread(rest), keepsText: zip(old, rest).map { keepsText && $0 != nil && $1 != nil },
                      swing: 8, duration: DesignTokens.Animation.glassMorph))
        } else if morph != nil, samePlates {
            morph?.to = Self.stacked(rest)              // a split on its way lands on the new widths
        } else if old != rest {
            settle()
        }
    }

    /// How large a pill saying `content` is at rest.
    package static func size(of content: Content) -> CGSize { size(of: parts(of: content)) }

    private static func size(of parts: [Part?]) -> CGSize {
        let widths = parts.compactMap { $0?.width }
        return CGSize(width: widths.reduce(0, +) + CGFloat(widths.count - 1) * DesignTokens.Pill.sectionGap, height: DesignTokens.Pill.height)
    }

    /// What each plate says, in the order of `Slot`. There is more room at the pill's two ends than
    /// between its plates.
    private static func parts(of content: Content) -> [Part?] {
        let end: CGFloat = 8, inner: CGFloat = 6
        switch content {
        case .size(let width, let height, let zoom):
            return [zoom.map { Part(zoom: $0, left: end, right: inner) },
                    Part("W", width, left: zoom == nil ? end : inner, right: inner), Part("H", height, left: inner, right: end)]
        case .position(let axis, let value, let zoom):
            return [zoom.map { Part(zoom: $0, left: end, right: inner) },
                    Part(axis, value, left: zoom == nil ? end : inner, right: end), nil]
        case .action(let name):
            return [nil, Part(PillRenderer.plain(name, size: 12), left: end, right: end), nil]
        }
    }

    /// A frame for every plate: one the pill has no use for lies under the main plate, which the
    /// container draws as one piece of glass.
    private static func stacked(_ rest: [CGRect?]) -> [CGRect] {
        rest.map { $0 ?? rest[Slot.main.rawValue] ?? .zero }
    }

    /// Which way each plate swings as they part, in gaps from the pill's middle.
    private static func spread(_ rest: [CGRect?]) -> [CGFloat] {
        let used = rest.indices.filter { rest[$0] != nil }
        return rest.indices.map { i in
            let place = used.firstIndex(of: i) ?? used.firstIndex(of: Slot.main.rawValue) ?? 0
            return CGFloat(place) - CGFloat(used.count - 1) / 2
        }
    }

    // MARK: - Where it is

    private var origin = CGPoint.zero

    /// Put the pill's bottom left corner at `point` of its superview. `glides` slides it there (a flip
    /// to the cursor's other side) instead of jumping.
    package func move(to point: CGPoint, glides: Bool = false) {
        guard point != origin else { return }
        origin = point
        guard let layer = layer as? MovedLayer else { return }
        let old = layer.presentation()?.transform ?? layer.transform
        let new = CATransform3DMakeTranslation(point.x, point.y, 0)
        CATransaction.instant { layer.offset = new }
        guard glides, !isHidden else {
            // A slide still on its way ends here: the cursor has moved on
            if layer.animation(forKey: "glide") != nil { layer.removeAnimation(forKey: "glide") }
            return
        }
        let slide = CABasicAnimation(keyPath: "transform")
        slide.fromValue = old
        slide.toValue = new
        slide.duration = DesignTokens.Animation.fast
        slide.timingFunction = CAMediaTimingFunction(name: .easeOut)
        layer.add(slide, forKey: "glide")
    }

    /// Show or hide it at once.
    package var isShown: Bool {
        get { !isHidden }
        set {
            guard newValue == isHidden else { return }
            if !newValue { settle() }
            isHidden = !newValue
        }
    }

    /// Fade away, then leave the window.
    package func fadeOutAndRemove() {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = DesignTokens.Animation.fast
            animator().alphaValue = 0
        }, completionHandler: { [self] in removeFromSuperview() })
    }

    // MARK: - Split and morph

    /// The plates on their way from one shape to another. Always all of them: one the pill doesn't use
    /// lies under another, which the container draws as one.
    package struct Morph {
        package var from: [CGRect]
        package var to: [CGRect]
        /// Which way each plate swings, in gaps from the pill's middle. All 0 if they end up as one.
        package var spread: [CGFloat]
        /// Which plates' text shows all the way. The others' comes in once there is room for it.
        package var keepsText: [Bool]
        /// How much wider than their rest the gaps between the plates swing, on the way.
        package var swing: CGFloat
        package var duration: CFTimeInterval
        package var start: CFTimeInterval = 0

        package init(from: [CGRect], to: [CGRect], spread: [CGFloat], keepsText: [Bool], swing: CGFloat, duration: CFTimeInterval) {
            (self.from, self.to, self.spread, self.keepsText, self.swing, self.duration) = (from, to, spread, keepsText, swing, duration)
        }

        private var parts: Bool { spread.contains { $0 != 0 } }

        /// Where the swing is widest. The plates let go of each other before it, and stay apart after.
        private static let widest: CGFloat = 0.55

        package func frames(at t: CGFloat) -> [CGRect] {
            let e = phase(t, 0, parts ? 0.7 : 1, Ease.out)
            let gap = swing * (t < Self.widest ? phase(t, 0.12, Self.widest, Ease.inOut) : 1 - phase(t, Self.widest, 1, Ease.inOut))
            return zip(from, to).enumerated().map { i, pair in
                let (a, b) = pair
                let x = a.minX + (b.minX - a.minX) * e + gap * spread[i]
                return CGRect(x: x, y: b.minY, width: a.width + (b.width - a.width) * e, height: b.height)
            }
        }

        /// Whether near plates run into each other at `t`.
        package func joins(at t: CGFloat) -> Bool { !parts || t < Self.widest }

        /// How much of each plate's text shows.
        package func textStrengths(at t: CGFloat) -> [CGFloat] {
            keepsText.map { $0 ? 1 : phase(t, 0.3, 0.75, Ease.inOut) }
        }
    }

    private var morph: Morph?
    private var link: CADisplayLink?

    /// Show the pill: a drop at its middle that stretches and parts into its plates. With Reduce
    /// Motion it is just there.
    package func split() {
        isHidden = false
        guard !rest.isEmpty, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return settle() }
        let side = size.height
        let drop = CGRect(x: (size.width - side) / 2, y: 0, width: side, height: side)
        run(Morph(from: plates.map { _ in drop }, to: Self.stacked(rest), spread: Self.spread(rest),
                  keepsText: plates.map { _ in false }, swing: 10, duration: DesignTokens.Animation.glassSplit))
    }

    private func run(_ morph: Morph) {
        self.morph = morph
        self.morph?.start = CACurrentMediaTime()
        for plate in plates { plate.glass.isHidden = false }
        place(morph.frames(at: 0), text: morph.textStrengths(at: 0), joins: true)
        if link == nil {
            link = displayLink(target: self, selector: #selector(step(_:)))
            link?.add(to: .main, forMode: .common)
        }
        link?.isPaused = false
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let morph else { return settle() }
        let t = CGFloat(min(max((link.targetTimestamp - morph.start) / morph.duration, 0), 1))
        guard t < 1 else { return settle() }
        place(morph.frames(at: t), text: morph.textStrengths(at: t), joins: morph.joins(at: t))
    }

    /// End any morph, at rest.
    private func settle() {
        morph = nil
        link?.invalidate()              // it holds on to this view
        link = nil
        guard !rest.isEmpty else { return }
        place(Self.stacked(rest), text: plates.map { _ in 1 }, joins: false)
        for (plate, frame) in zip(plates, rest) { plate.glass.isHidden = frame == nil }
    }

    private func place(_ frames: [CGRect], text: [CGFloat], joins: Bool) {
        let margin = Self.margin
        let room = CGRect(x: -margin, y: 0, width: size.width + margin * 2, height: size.height)
        if container.frame != room {
            container.frame = room
            container.contentView?.frame = CGRect(origin: .zero, size: room.size)
        }
        let spacing = joins ? Self.reach : 0
        if container.spacing != spacing { container.spacing = spacing }
        for (plate, frame) in zip(plates, frames) { plate.frame = frame.offsetBy(dx: margin, dy: 0) }
        CATransaction.instant {
            for (plate, strength) in zip(plates, text) where plate.text.opacity != Float(strength) { plate.text.opacity = Float(strength) }
        }
    }
}
