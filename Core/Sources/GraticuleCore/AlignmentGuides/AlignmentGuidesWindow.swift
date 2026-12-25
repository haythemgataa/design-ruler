import AppKit
import QuartzCore

/// Fullscreen overlay window for the Alignment Guides command.
/// Subclasses OverlayWindow for shared window config, tracking, throttle, hint bar, and ESC.
/// Contains only: guide line management, direction/style cycling, cursor direction state.
/// Cursor management via CursorManager (resize ↔ pointingHand).
package final class AlignmentGuidesWindow: OverlayWindow {
    private var guideLineManager: GuideLineManager!
    private var guidelineView: NSView!

    /// Read from the manager rather than mirrored, so it can't disagree with the preview line
    /// (a session may start horizontal).
    private var cursorDirection: Direction { guideLineManager.direction }

    // Typed callback for multi-monitor activation
    package var onActivate: ((AlignmentGuidesWindow) -> Void)?

    // Command-specific callbacks
    package var onSpacebarPressed: (() -> Void)?
    package var onSpacebarReleased: (() -> Void)?
    package var onTabPressed: (() -> Void)?
    package var onTabReleased: (() -> Void)?

    /// Create a fullscreen alignment guides window for the given screen, in the session's
    /// style and direction so the first frame (and the launch cursor) already match them.
    package static func create(for screen: NSScreen, screenshot: CGImage?, hideHintBar: Bool,
                               style: GuideLineStyle, direction: Direction) -> AlignmentGuidesWindow {
        let window = AlignmentGuidesWindow(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        OverlayWindow.configureOverlay(window, for: screen)
        window.setupViews(screenFrame: screen.frame, screenshot: screenshot, hideHintBar: hideHintBar)
        window.guideLineManager.setPreviewStyle(style)
        window.guideLineManager.setDirection(direction)
        window.setupTrackingArea()
        return window
    }

    private func setupViews(screenFrame: CGRect, screenshot: CGImage?, hideHintBar: Bool) {
        let size = screenFrame.size
        let containerView = NSView(frame: NSRect(origin: .zero, size: size))

        // Background view hosts the screenshot. The guides, zoom lens and hint bar are drawn over it.
        setupContentLayer(screenshot: screenshot, screenSize: size)
        let bgView = NSView(frame: NSRect(origin: .zero, size: size))
        bgView.wantsLayer = true
        bgView.layer!.addSublayer(contentLayer!)
        contentLayer?.contentsScale = backingScaleFactor
        containerView.addSubview(bgView)

        // Guideline view (transparent, no hit testing needed)
        let guidelineView = NSView(frame: NSRect(origin: .zero, size: size))
        guidelineView.wantsLayer = true
        containerView.addSubview(guidelineView)
        self.guidelineView = guidelineView

        let pill = GlassPill()
        containerView.addSubview(pill)
        self.guideLineManager = GuideLineManager(
            parentLayer: guidelineView.layer!,
            pill: pill,
            scale: backingScaleFactor,
            screenSize: size
        )

        // The zoom lens, over every guide and its pill; the guides show again inside it
        let lens = addLens(to: containerView, screenshot: screenshot)
        guideLineManager.attach(lensMarks: lens.marks, lensColors: lens.colors)

        contentView = containerView

        // Use base's shared hint bar setup with alignment guides mode
        setupHintBar(mode: .alignmentGuides, screenSize: size, screenshot: screenshot, hideHintBar: hideHintBar, container: containerView)
    }

    // MARK: - Coordinates

    /// The guides still place themselves through the old zoom mapping, which is now always 1x:
    /// nothing on screen scales, zoom is a lens. A window point is a capture point.
    private let zoomState = ZoomState()

    /// Where the guide goes with the cursor at `windowPoint`: on the nearest boundary between two
    /// pixels, on both axes. It draws sharp there, and stays on an edge at any zoom.
    private func capturePoint(from windowPoint: NSPoint) -> NSPoint {
        let scale = backingScaleFactor
        return NSPoint(x: (windowPoint.x * scale).rounded() / scale, y: (windowPoint.y * scale).rounded() / scale)
    }

    /// The lens is centered on the guide, so the guide runs straight through it from rim to rim.
    /// Along the guide it goes by pixels, like Measure's.
    override package func lensSpot(for windowPoint: NSPoint) -> CGPoint {
        var spot = super.lensSpot(for: windowPoint)
        let guide = capturePoint(from: windowPoint), scale = backingScaleFactor
        if cursorDirection == .vertical {
            spot.x = (guide.x * scale).rounded()
        } else {
            spot.y = ((screenBounds.height - guide.y) * scale).rounded()
        }
        return spot
    }

    /// Redraw the guides in the lens, and tell it where the guide on the cursor runs to its rim.
    private func showGuidesInLens() {
        guideLineManager.showInLens(lens)
        let vertical = cursorDirection == .vertical, runs = guideLineManager.hasLineOnCursor
        zoomLens?.arms = RimArms(left: runs && !vertical, right: runs && !vertical, up: runs && vertical, down: runs && vertical)
    }

    // MARK: - Coordinator-dispatched actions

    /// Cycle color style (called by coordinator on the active window).
    package func performCycleStyle() {
        if hintBarView.superview != nil { hintBarView.pressKey(.space) }
        guideLineManager.cycleStyle(windowPoint: lastCursorPosition)
        showGuidesInLens()
    }

    package func releaseSpaceKey() {
        if hintBarView.superview != nil { hintBarView.releaseKey(.space) }
    }

    /// Toggle line direction (called by coordinator on the active window).
    package func performToggleDirection() {
        if hintBarView.superview != nil { hintBarView.pressKey(.tab) }
        guideLineManager.toggleDirection(windowPoint: lastCursorPosition)
        trackCursor(to: lastCursorPosition)         // the lens centers on the guide, which has turned
        showGuidesInLens()
        let newCursor: NSCursor = cursorDirection == .vertical ? .resizeLeftRight : .resizeUpDown
        CursorManager.shared.updateResize(newCursor)
    }

    package func releaseTabKey() {
        if hintBarView.superview != nil { hintBarView.releaseKey(.tab) }
    }

    package var currentGuideLineStyle: GuideLineStyle {
        guideLineManager.currentStyleValue
    }

    package var currentGuideLineDirection: Direction {
        guideLineManager.direction
    }

    // MARK: - Overridable Hooks

    override package func handleActivation() {
        onActivate?(self)
    }

    override package func showInitialState() {
        initCursorPosition()
        guideLineManager.updateForZoom(zoomState)
        guideLineManager.showPreview()
        let cp = capturePoint(from: lastCursorPosition)
        guideLineManager.updatePreview(capturePoint: cp, windowPoint: lastCursorPosition)
        let resizeCursor: NSCursor = cursorDirection == .vertical ? .resizeLeftRight : .resizeUpDown
        CursorManager.shared.showResize(resizeCursor)
        hintBarEntrance()

        guard let layer = guidelineView.layer else { return }
        let cursor = cp, style = guideLineManager.currentStyleValue
        let launch = SnapLaunch(
            cursor: cursor, scale: backingScaleFactor, direction: cursorDirection,
            color: style.useDifferenceBlend ? nil : style.color,
            room: cursorDirection == .vertical ? (cursor.y, screenBounds.height - cursor.y) : (cursor.x, screenBounds.width - cursor.x)
        )
        launch.onReveal = { [weak self] _ in self?.guideLineManager.showPillAfterLaunch() }
        launch.onFinish = { [weak self] in self?.guideLineManager.showLineAfterLaunch() }
        if startLaunch(launch, in: layer) { guideLineManager.holdForLaunch() }
    }

    override package func handleMouseMoved(to windowPoint: NSPoint) {
        let wasHovering = guideLineManager.hasHoveredLine
        let cp = capturePoint(from: windowPoint)

        // Check hover first so preview knows whether to show "Remove" or coordinates
        guideLineManager.updateHover(at: cp)
        guideLineManager.updatePreview(capturePoint: cp, windowPoint: windowPoint)

        // Cursor transitions via CursorManager (only on state change)
        let isHovering = guideLineManager.hasHoveredLine
        if isHovering != wasHovering {
            if isHovering {
                CursorManager.shared.transitionToPointingHand()
            } else {
                CursorManager.shared.transitionBack()
            }
        }

        showGuidesInLens()
    }

    override package func lensDidChange() {
        // A frame of a zoom change: redraw the guides in the lens, and the preview so its pill
        // stays clear of the glass
        showGuidesInLens()
        guideLineManager.updatePreview(capturePoint: capturePoint(from: lastCursorPosition), windowPoint: lastCursorPosition)
    }

    override package func handleKeyDown(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 48: onTabPressed?()
        case 49: onSpacebarPressed?()
        default: break
        }
    }

    override package func deactivate() {
        finishLaunch()
        guideLineManager.hidePreview()
        if guideLineManager.hasHoveredLine {
            guideLineManager.updateHover(at: NSPoint(x: -100, y: -100))
            CursorManager.shared.transitionBack()
        }
    }

    // MARK: - Multi-monitor Activation

    package func activate(firstMoveAlreadyReceived: Bool, currentStyle: GuideLineStyle, currentDirection: Direction) {
        initCursorPosition()
        guideLineManager.setPreviewStyle(currentStyle)
        guideLineManager.setDirection(currentDirection)
        guideLineManager.updateForZoom(zoomState)
        let resizeCursor: NSCursor = cursorDirection == .vertical ? .resizeLeftRight : .resizeUpDown
        CursorManager.shared.updateResize(resizeCursor)
        guideLineManager.showPreview()
        let cp = capturePoint(from: lastCursorPosition)
        guideLineManager.updatePreview(capturePoint: cp, windowPoint: lastCursorPosition)
        if hintBarView.superview != nil {
            hintBarView.updatePosition(cursorY: lastCursorPosition.y, screenHeight: screenBounds.height)
        }
    }

    // MARK: - Event Handling (Subclass-specific)

    override package func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: mouseDown(with: event)
        default: super.sendEvent(event)
        }
    }

    override package func mouseDown(with event: NSEvent) {
        onActivity?()
        finishLaunch()
        let windowPoint = event.locationInWindow

        // Hover-first conflict resolution: if hovering a line, remove it instead of placing
        if let hoveredLine = guideLineManager.hoveredLine {
            guideLineManager.removeLine(hoveredLine, windowPoint: windowPoint)
            guideLineManager.resetRemoveMode()
            let cp = capturePoint(from: windowPoint)
            guideLineManager.updatePreview(capturePoint: cp, windowPoint: windowPoint)
            showGuidesInLens()
            CursorManager.shared.transitionBack()
            return
        }

        guideLineManager.placeGuide(windowPoint: windowPoint)
        showGuidesInLens()
    }

    override package func keyUp(with event: NSEvent) {
        switch Int(event.keyCode) {
        case 48: onTabReleased?()
        case 49: onSpacebarReleased?()
        default: break
        }
    }
}
