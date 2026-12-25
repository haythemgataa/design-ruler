import AppKit
import QuartzCore

/// Base class for fullscreen overlay windows shared by both Measure and Alignment Guides.
///
/// Provides: shared NSWindow configuration (10 properties), tracking area setup,
/// hint bar creation/positioning/collapse, throttled mouse move with first-move detection,
/// ESC key handling, mouseEntered delegation, and zoom: a lens on the cursor, opened by
/// scrolling, pinching or Z (CLAUDE.md section 8).
///
/// Subclasses override hook methods (handleMouseMoved, handleKeyDown, handleActivation,
/// showInitialState, deactivate) for command-specific behavior.
package class OverlayWindow: NSWindow, OverlayWindowProtocol {
    package private(set) var targetScreen: NSScreen!
    package var hintBarView: HintBarView!
    package var screenBounds: CGRect = .zero
    private var lastMoveTime: Double = 0
    package private(set) var hasReceivedFirstMove = false
    package private(set) var lastCursorPosition: NSPoint = .zero

    /// The screenshot. It never scales or moves: zoom is a lens over it.
    package var contentLayer: CALayer?

    // Zoom (per window)
    /// The lens as it shows now: closed at 1x, and always on the cursor's pixel (or guide).
    package private(set) var lens = Lens()
    /// The lens's layers, once `addLens` has made them.
    package private(set) var zoomLens: ZoomLens?
    private var zoomControl = ZoomControl()
    private var zoomLink: CADisplayLink?
    private var lastZoomFrame: CFTimeInterval = 0
    private var launch: LaunchAnimation?

    // Callbacks for multi-monitor coordination
    package var onRequestExit: (() -> Void)?
    package var onFirstMove: (() -> Void)?
    package var onActivity: (() -> Void)?

    // MARK: - Shared Configuration

    /// Apply standard overlay window properties. Called by subclass `create()` factories
    /// immediately after NSWindow init.
    package static func configureOverlay(_ window: OverlayWindow, for screen: NSScreen) {
        window.setFrame(screen.frame, display: false)
        window.targetScreen = screen
        window.screenBounds = screen.frame
        window.level = .statusBar
        window.isOpaque = true
        window.hasShadow = false
        window.backgroundColor = .black
        window.acceptsMouseMovedEvents = true
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    // MARK: - Tracking Area

    package func setupTrackingArea() {
        guard let cv = contentView else { return }
        // `.cursorUpdate` enables cursorUpdate(with:) callbacks — without it, the system
        // would apply its own cursor logic and our CursorManager state would be overridden.
        let area = NSTrackingArea(
            rect: cv.bounds,
            options: [.mouseEnteredAndExited, .cursorUpdate, .activeAlways],
            owner: self, userInfo: nil
        )
        cv.addTrackingArea(area)
    }

    /// Take over cursor management from the system. With `.cursorUpdate` on the tracking
    /// area, the system calls this instead of applying its own cursor logic. Not calling
    /// super is intentional — it prevents the system from resetting our managed cursor.
    override package func cursorUpdate(with event: NSEvent) {
        CursorManager.shared.applyCursor()
    }

    // MARK: - Hint Bar

    /// Collapse the hint bar from expanded to compact keycap-only layout.
    package func collapseHintBar() {
        guard hintBarView.superview != nil else { return }
        hintBarView.animateToCollapsed()
    }

    /// Create and configure the hint bar. Parameterized by mode so both commands share one path.
    /// Critical: setMode() MUST be called BEFORE configure() per CLAUDE.md.
    package func setupHintBar(mode: HintBarMode, screenSize: CGSize, screenshot: CGImage?, hideHintBar: Bool, container: NSView) {
        let hv = HintBarView(frame: .zero)
        self.hintBarView = hv
        if !hideHintBar {
            if mode != .inspect { hv.setMode(mode) }
            hv.configure(screenWidth: screenSize.width, screenHeight: screenSize.height, screenshot: screenshot)
            container.addSubview(hv)
        }
    }

    /// Show hint bar entrance animation.
    package func hintBarEntrance() {
        if hintBarView.superview != nil { hintBarView.animateEntrance() }
    }

    // MARK: - Background

    /// Set frozen screenshot as background using CALayer (bypasses NSImage DPI scaling).
    package func setBackground(_ cgImage: CGImage, below referenceView: NSView) {
        guard let container = contentView else { return }
        let bgView = NSView(frame: NSRect(origin: .zero, size: screenBounds.size))
        bgView.wantsLayer = true
        bgView.layer?.contents = cgImage
        bgView.layer?.contentsGravity = .resize
        container.addSubview(bgView, positioned: .below, relativeTo: referenceView)
    }

    // MARK: - Screenshot Layer

    /// Create the layer that holds the screenshot. Subclasses call this during setupViews, then
    /// add contentLayer as a sublayer of their background view, under their own drawing.
    package func setupContentLayer(screenshot: CGImage?, screenSize: CGSize) {
        let layer = CALayer()
        layer.anchorPoint = CGPoint(x: 0, y: 0)
        layer.bounds = NSRect(origin: .zero, size: screenSize)
        layer.position = .zero
        layer.contentsGravity = .resize
        layer.magnificationFilter = .nearest
        layer.minificationFilter = .nearest
        if let img = screenshot {
            layer.contents = img
        }
        self.contentLayer = layer
    }

    // MARK: - Launch Animation

    /// Play the tool's launch animation over `layer`, which holds the tool's own drawing. The subclass
    /// keeps that drawing hidden and brings it in from the animation's callbacks. Only the cursor's
    /// screen has one. Returns false with Reduce Motion: show everything right away instead.
    package func startLaunch(_ animation: LaunchAnimation, in layer: CALayer) -> Bool {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return false }
        cancelLaunch()
        launch = animation
        animation.start(in: layer)
        return true
    }

    /// The user is getting to work (a click, a key press): show the tool's own drawing now.
    package func finishLaunch() {
        launch?.finish()
        launch = nil
    }

    /// Remove the launch animation without a trace. Called on exit.
    package func cancelLaunch() {
        launch?.cancel()
        launch = nil
    }

    // MARK: - Zoom Lens

    /// Make the lens and put it in `container`, over every view the subclass has added so far:
    /// what the lens should cover goes in before it, what should stay readable after.
    package func addLens(to container: NSView, screenshot: CGImage?) -> ZoomLens {
        let size = screenBounds.size
        let made = ZoomLens(screenshot: screenshot, screenSize: size, scale: backingScaleFactor)
        made.needsDrawing = { [weak self] in self?.drawLens() }
        zoomLens = made
        let view = NSView(frame: NSRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.addSublayer(made.root)
        container.addSubview(view)
        return made
    }

    /// The screenshot pixel under a window point, counted from the top left.
    package func pixel(at windowPoint: NSPoint) -> (x: Int, y: Int) {
        let scale = backingScaleFactor
        let across = Int((screenBounds.width * scale).rounded()), down = Int((screenBounds.height * scale).rounded())
        return (min(max(Int(windowPoint.x * scale), 0), across - 1),
                min(max(Int((screenBounds.height - windowPoint.y) * scale), 0), down - 1))
    }

    /// Put the lens on a spot of the screenshot, counted in its pixels from the top left. Called with
    /// `lensSpot` on every mouse move; Measure calls it again with the pixel its detector read, so the
    /// two can never differ. Only moves the model: the lens is drawn once the move has been handled.
    package func aimLens(at spot: CGPoint) {
        let isClosing = lens.isClosing
        lens = Lens(zoom: lens.zoom, spot: spot, screenHeight: screenBounds.height, scale: backingScaleFactor)
        lens.isClosing = isClosing
    }

    /// Draw the lens where the model says it is.
    private func drawLens() {
        guard let zoomLens else { return }
        CATransaction.instant { zoomLens.show(lens) }
    }

    /// Change the zoom asked for, and ease the lens toward it frame by frame.
    private func zoom(_ change: (inout ZoomControl) -> Void) {
        change(&zoomControl)
        guard zoomLens != nil else { return }
        if zoomLink == nil {
            zoomLink = displayLink(target: self, selector: #selector(zoomFrame(_:)))
            zoomLink?.add(to: .main, forMode: .common)
        }
        zoomLink?.isPaused = false
    }

    /// One frame of a zoom change. Every frame redraws the glass, so the window keeps changing
    /// for as long as this runs (CLAUDE.md, section 18, on animations that hold still).
    @objc private func zoomFrame(_ link: CADisplayLink) {
        let elapsed = lastZoomFrame > 0 ? min(link.timestamp - lastZoomFrame, 0.05) : 1.0 / 60
        lastZoomFrame = link.timestamp
        let time = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : LensLook.zoomTime
        lens.zoom = zoomControl.eased(from: lens.zoom, after: elapsed, time: time)
        lens.isClosing = zoomControl.target == 1
        lensDidChange()
        drawLens()
        if lens.zoom == zoomControl.target {
            link.isPaused = true
            lastZoomFrame = 0
        }
    }

    /// Close the lens at once. Called on exit and when the cursor leaves for another screen.
    package func resetZoom() {
        // The link holds on to its target, this window: let it go, or the window never goes away
        zoomLink?.invalidate()
        zoomLink = nil
        lastZoomFrame = 0
        zoomControl.reset()
        defer { zoomLens?.releaseGlass() }
        guard lens.isOpen else { return }
        lens.zoom = 1
        lensDidChange()
        drawLens()
    }

    override package func scrollWheel(with event: NSEvent) {
        onActivity?()
        finishLaunch()
        if event.phase == .began { zoomControl.startGesture() }
        // A trackpad reports points scrolled, a wheel reports notches
        let steps = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.006 : min(max(event.scrollingDeltaY * 0.25, -1), 1)
        if steps != 0 { zoom { $0.nudge(by: steps) } }
    }

    override package func magnify(with event: NSEvent) {
        onActivity?()
        finishLaunch()
        if event.phase == .began { zoomControl.startGesture() }
        zoom { $0.nudge(by: log2(max(1 + event.magnification, 0.1))) }
    }

    // MARK: - Window Properties

    override package var canBecomeKey: Bool { true }
    override package var canBecomeMain: Bool { true }

    // MARK: - Event Handling

    override package func mouseEntered(with event: NSEvent) {
        handleActivation()
    }

    override package func mouseMoved(with event: NSEvent) {
        let now = CACurrentMediaTime()
        guard now - lastMoveTime >= 0.014 else { return }
        lastMoveTime = now
        onActivity?()

        if !hasReceivedFirstMove {
            hasReceivedFirstMove = true
            onFirstMove?()
        }

        let windowPoint = event.locationInWindow
        lastCursorPosition = windowPoint

        // Aim the lens BEFORE the subclass draws what it shows inside it, and draw it after
        aimLens(at: lensSpot(for: windowPoint))
        launch?.cursorMoved(to: windowPoint)
        handleMouseMoved(to: windowPoint)
        if lens.isOpen { drawLens() }

        if hintBarView.superview != nil {
            hintBarView.updatePosition(cursorY: windowPoint.y, screenHeight: screenBounds.height)
        }
    }

    override package func keyDown(with event: NSEvent) {
        onActivity?()
        if Int(event.keyCode) == 53 { // ESC
            if hintBarView.superview != nil { hintBarView.pressKey(.esc) }
            onRequestExit?()
            return
        }
        finishLaunch()
        if OverlayWindow.types(event, "z", ansiKeyCode: 6) { // Z — zoom toggle (shared infrastructure)
            guard !event.isARepeat else { return }  // holding Z must not keep cycling levels
            if hintBarView.superview != nil { hintBarView.pressKey(.zoom) }
            zoom { $0.stepUp() }
            if hintBarView.superview != nil { hintBarView.flashZoom(zoomControl.target) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.hintBarView.releaseKey(.zoom)
            }
            return
        }
        handleKeyDown(with: event)
    }

    /// Whether a key press types `letter`: by the character, not the key's position, so a letter
    /// shortcut follows AZERTY/QWERTZ layouts (keyCode 6 is Z on QWERTY, W on AZERTY, Y on
    /// QWERTZ). Layouts without Latin letters fall back to the letter's position on an ANSI keyboard.
    package static func types(_ event: NSEvent, _ letter: Unicode.Scalar, ansiKeyCode: UInt16) -> Bool {
        guard let scalars = event.charactersIgnoringModifiers?.lowercased().unicodeScalars,
              scalars.count == 1, let scalar = scalars.first else { return false }
        return scalar.isASCII ? scalar == letter : event.keyCode == ansiKeyCode
    }

    // MARK: - Subclass Helpers

    /// Mark first move as received. For subclass activation paths where a sibling window
    /// already processed the first move.
    package func markFirstMoveReceived() {
        hasReceivedFirstMove = true
    }

    /// Record the cursor for a mouse event that isn't a plain move (Measure's clicks and drags),
    /// and keep the lens on it.
    package func trackCursor(to windowPoint: NSPoint) {
        lastCursorPosition = windowPoint
        aimLens(at: lensSpot(for: windowPoint))
        if lens.isOpen { drawLens() }
    }

    /// Initialize lastCursorPosition from current mouse location (window-local coords).
    /// Used by subclasses in showInitialState/activate to avoid (0,0) artifacts.
    package func initCursorPosition() {
        let mouse = NSEvent.mouseLocation
        lastCursorPosition = NSPoint(
            x: mouse.x - screenBounds.origin.x,
            y: mouse.y - screenBounds.origin.y
        )
    }

    // MARK: - Overridable Hooks

    /// Called on mouseEntered. Subclasses override to call their typed onActivate callback.
    package func handleActivation() {
        // Subclasses override to call their typed onActivate callback
    }

    /// Called on mouseMoved after throttle, first-move detection, cursor position tracking,
    /// and aiming the lens. Hint bar positioning runs AFTER this.
    package func handleMouseMoved(to windowPoint: NSPoint) {
        // Subclasses override for command-specific mouse move handling
    }

    /// Called on keyDown for all non-ESC keys.
    package func handleKeyDown(with event: NSEvent) {
        // Subclasses override for command-specific key handling
    }

    /// Show command-specific initial state on launch.
    package func showInitialState() {
        // Subclasses override for command-specific initial state
    }

    /// Deactivate this window when cursor leaves for another screen.
    package func deactivate() {
        // Subclasses override for command-specific deactivation
    }

    /// The spot of the screenshot the lens goes on with the cursor at `windowPoint`, in its pixels from
    /// the top left: the middle of the pixel under it. Guides override to center it on their line.
    package func lensSpot(for windowPoint: NSPoint) -> CGPoint {
        let under = pixel(at: windowPoint)
        return CGPoint(x: CGFloat(under.x) + 0.5, y: CGFloat(under.y) + 0.5)
    }

    /// Called on every frame of a zoom change, before the lens is redrawn. Subclasses override to
    /// redraw what they show inside the lens and move what the lens would cover.
    package func lensDidChange() {
        // Subclasses override for what they draw in and around the lens
    }
}
