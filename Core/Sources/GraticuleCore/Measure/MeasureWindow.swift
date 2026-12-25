import AppKit
import QuartzCore

/// Fullscreen overlay window for the Measure command.
/// Subclasses OverlayWindow for shared window config, tracking, throttle, hint bar, and ESC.
/// Contains only: edge detection, crosshair rendering, selection/drag lifecycle, arrow keys.
package final class MeasureWindow: OverlayWindow {
    private var edgeDetector: EdgeDetector!
    private var crosshairView: CrosshairView!
    private var selectionManager: SelectionManager!
    private var isDragging = false
    private var isHoveringSelection = false
    /// What the crosshair last showed, to redraw it as the zoom lens opens and grows.
    private var shownEdges: DirectionalEdges?
    /// The cursor is on this screen: the crosshair is this window's to draw.
    private var isActive = false
    /// Over the screenshot, under the crosshair: a rectangle on each piece of text and each icon
    /// that lines pass through, in the color it sits on and half transparent. It looks faded, and no
    /// pixel of the screenshot is touched (the zoom lens shows it as it is).
    private let textFade = CALayer()
    /// Each area's rectangle, by where the area is (`ColorMap.TextArea.place`).
    private var fadeLayers: [SIMD4<Int32>: CALayer] = [:]
    private weak var barrel: BarrelLaunch?

    // Typed callback for multi-monitor activation
    package var onActivate: ((MeasureWindow) -> Void)?
    /// T was pressed: the coordinator switches Lines Pass Through Text on every screen.
    package var onToggleText: (() -> Void)?

    /// Create a fullscreen measure window for the given screen
    package static func create(for screen: NSScreen, edgeDetector: EdgeDetector, hideHintBar: Bool, screenshot: CGImage? = nil) -> MeasureWindow {
        let window = MeasureWindow(
            contentRect: NSRect(origin: .zero, size: screen.frame.size),
            styleMask: .borderless,
            backing: .buffered,
            defer: false,
            screen: screen
        )
        OverlayWindow.configureOverlay(window, for: screen)
        window.edgeDetector = edgeDetector
        window.setupViews(screenFrame: screen.frame, edgeDetector: edgeDetector, hideHintBar: hideHintBar, screenshot: screenshot)
        window.setupTrackingArea()
        return window
    }

    private func setupViews(screenFrame: CGRect, edgeDetector: EdgeDetector, hideHintBar: Bool, screenshot: CGImage? = nil) {
        let size = screenFrame.size
        let containerView = NSView(frame: NSRect(origin: .zero, size: size))

        // Background view hosts the screenshot. The crosshair, selections, zoom lens and hint
        // bar are drawn over it.
        setupContentLayer(screenshot: screenshot, screenSize: size)
        let bgView = NSView(frame: NSRect(origin: .zero, size: size))
        bgView.wantsLayer = true
        bgView.layer!.addSublayer(contentLayer!)
        contentLayer?.contentsScale = backingScaleFactor
        textFade.frame = CGRect(origin: .zero, size: size)
        // Its rectangles never overlap, so each can fade by itself: no offscreen the size of the screen
        textFade.allowsGroupOpacity = false
        textFade.opacity = edgeDetector.passesThroughText ? 1 : 0
        bgView.layer!.addSublayer(textFade)
        containerView.addSubview(bgView)

        let cv = CrosshairView(frame: NSRect(origin: .zero, size: size))
        cv.screenFrame = screenFrame
        self.crosshairView = cv
        containerView.addSubview(cv)

        // Over the crosshair and the selections' outlines: the selections' sizes, the zoom lens (which
        // shows the lines again, enlarged), the crosshair's own size
        let selectionPills = NSView(frame: NSRect(origin: .zero, size: size))
        containerView.addSubview(selectionPills)
        let lens = addLens(to: containerView, screenshot: screenshot)
        cv.attach(lens)
        containerView.addSubview(cv.pill)
        // Outlines go straight into the view's own layer: in a plain layer of their own, their blend
        // would see that layer only, not the screenshot
        self.selectionManager = SelectionManager(
            parentLayer: cv.layer!,
            pills: selectionPills,
            lensMarks: lens.marks,
            edgeDetector: edgeDetector,
            scale: backingScaleFactor
        )

        contentView = containerView
        containerView.wantsLayer = true
        containerView.layer?.masksToBounds = false

        // Use base's shared hint bar setup (mode defaults to .inspect)
        setupHintBar(mode: .inspect, screenSize: size, screenshot: screenshot, hideHintBar: hideHintBar, container: containerView)
    }

    /// Set frozen screenshot as content layer contents (called by coordinator after capture).
    package func setBackground(_ cgImage: CGImage) {
        contentLayer?.contents = cgImage
    }

    package var hasSelections: Bool { selectionManager.hasSelections }

    // MARK: - Coordinates

    /// A window point as an AppKit screen point, for EdgeDetector. The window's coordinates are
    /// the capture's: nothing on screen scales, zoom is a lens over it.
    private func screenPoint(from windowPoint: NSPoint) -> NSPoint {
        NSPoint(x: screenBounds.origin.x + windowPoint.x, y: screenBounds.origin.y + windowPoint.y)
    }

    /// Draw the crosshair for `edges`, with the cursor at `cursor`. The arms are anchored to the
    /// cursor's pixel, so they end exactly on their edges wherever on that pixel the cursor is,
    /// and the zoom lens sits on that same pixel.
    private func showCrosshair(_ edges: DirectionalEdges, at cursor: NSPoint, glides: Bool = false) {
        // The pixel's top-left corner: AX -> AppKit screen -> window
        let corner = CoordinateConverter.axToAppKit(edges.origin)
        let anchor = NSPoint(x: corner.x - screenBounds.origin.x, y: corner.y - screenBounds.origin.y)
        let scale = backingScaleFactor
        aimLens(at: CGPoint(x: (anchor.x * scale).rounded() + 0.5, y: ((screenBounds.height - anchor.y) * scale).rounded() + 0.5))
        shownEdges = edges
        crosshairView.update(cursor: cursor, edges: edges, anchor: anchor, lens: lens, glides: glides)
        selectionManager.updateLens(lens)
    }

    // MARK: - Text

    /// What lines pass through on this screen's capture: its text and icons. Lines pass through
    /// them from here on, they fade, and the reading under the cursor is taken again.
    package func setText(_ mask: TextMask) {
        edgeDetector.setText(mask)
        showTextAreas()
        rereadAtCursor()
    }

    /// Lines Pass Through Text was switched: the text fades or comes back, and the reading changes.
    package func textPassingChanged() {
        let opacity: Float = edgeDetector.passesThroughText ? 1 : 0
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            CATransaction.instant { textFade.opacity = opacity }
        } else {
            CATransaction.animated(duration: DesignTokens.Animation.standard) { textFade.opacity = opacity }
        }
        rereadAtCursor()
    }

    /// A rectangle for every area the detector kept. One that is already there stays, fading in
    /// or faded as it is: more text found elsewhere changes at most its color, by a level.
    private func showTextAreas() {
        let areas = edgeDetector.textAreas
        let current = Set(areas.map(\.place))
        let gone = fadeLayers.filter { !current.contains($0.key) }
        let goneRects = gone.values.map(\.frame)
        let scale = backingScaleFactor
        let fades = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        CATransaction.instant {
            for area in areas {
                // In the capture's own color space, or it wouldn't match the pixels around the text
                let color = edgeDetector.color(of: area, alpha: 0.5)
                if let layer = fadeLayers[area.place] {
                    layer.backgroundColor = color
                    continue
                }
                let rect = area.rect
                let layer = CALayer()
                layer.frame = CGRect(x: rect.minX / scale, y: screenBounds.height - rect.maxY / scale,
                                     width: rect.width / scale, height: rect.height / scale)
                layer.backgroundColor = color
                textFade.addSublayer(layer)
                fadeLayers[area.place] = layer
                // New text fades in. An area that takes over from one that went (the same text,
                // cut up another way once its neighbors are known) is there at once
                if fades, !goneRects.contains(where: { $0.intersects(layer.frame) }) {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 0
                    fade.duration = DesignTokens.Animation.standard
                    fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    layer.add(fade, forKey: "fade")
                }
            }
            for (place, layer) in gone {
                layer.removeFromSuperlayer()
                fadeLayers[place] = nil
            }
        }
    }

    /// Take the reading again where the cursor is: what a line stops at has changed under it.
    /// The arms glide to their new edges, and a launch animation still on its way lands on them.
    private func rereadAtCursor() {
        guard isActive, !isDragging, !isHoveringSelection, let edges = edgeDetector.reread() else { return }
        let cursor = crosshairView.cursorPosition
        showCrosshair(edges, at: cursor, glides: true)
        barrel?.retarget(reach(of: edges, from: cursor))
    }

    /// How far the crosshair's arms run from `cursor`: to their edges, or to the screen's.
    private func reach(of edges: DirectionalEdges, from cursor: NSPoint) -> BarrelLaunch.Reach {
        BarrelLaunch.Reach(
            left: edges.left?.distance ?? cursor.x, right: edges.right?.distance ?? screenBounds.width - cursor.x,
            top: edges.top?.distance ?? screenBounds.height - cursor.y, bottom: edges.bottom?.distance ?? cursor.y
        )
    }

    // MARK: - Overridable Hooks

    override package func handleActivation() {
        onActivate?(self)
    }

    override package func lensDidChange() {
        // A frame of a zoom change: the lens has a new size, the cursor is where it was
        selectionManager.updateLens(lens)
        guard let edges = shownEdges else { return }
        let corner = CoordinateConverter.axToAppKit(edges.origin)
        let anchor = NSPoint(x: corner.x - screenBounds.origin.x, y: corner.y - screenBounds.origin.y)
        crosshairView.update(cursor: crosshairView.cursorPosition, edges: edges, anchor: anchor, lens: lens)
    }

    override package func showInitialState() {
        isActive = true
        CursorManager.shared.hide()
        // Seed lastCursorPosition so a zoom before the first mouse move opens the lens on the
        // cursor instead of at (0,0), the bottom-left corner.
        initCursorPosition()
        hintBarEntrance()

        // Real readings from the first frame; the launch animation slides its scale onto these edges
        let cursor = lastCursorPosition
        crosshairView.hideForDrag()
        guard let edges = edgeDetector.onMouseMoved(at: screenPoint(from: cursor)), let layer = crosshairView.layer else { return }
        showCrosshair(edges, at: cursor)
        let launch = BarrelLaunch(cursor: cursor, scale: backingScaleFactor, reach: reach(of: edges, from: cursor))
        launch.onReveal = { [weak self] in self?.crosshairView.reveal(over: $0) }
        if startLaunch(launch, in: layer) {
            barrel = launch
        } else {
            crosshairView.reveal(over: 0)
        }
    }

    override package func handleMouseMoved(to windowPoint: NSPoint) {
        let appKitScreenPoint = screenPoint(from: windowPoint)

        guard let edges = edgeDetector.onMouseMoved(at: appKitScreenPoint) else { return }

        // Selection hover state
        let cp = windowPoint
        if selectionManager.hasSelections, let _ = selectionManager.hitTest(cp) {
            if !isHoveringSelection {
                isHoveringSelection = true
                crosshairView.hideForDrag()
                CursorManager.shared.transitionToPointingHand()
            }
            selectionManager.updateHover(at: cp)
            selectionManager.updateLens(lens)
            return
        } else if isHoveringSelection {
            isHoveringSelection = false
            crosshairView.showAfterDrag()
            CursorManager.shared.transitionBack()
            selectionManager.updateHover(at: cp)
        }

        showCrosshair(edges, at: windowPoint)
    }

    override package func handleKeyDown(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        let hintVisible = hintBarView.superview != nil
        // T by the letter it types, like Z: lines pass through text, or stop at it
        if OverlayWindow.types(event, "t", ansiKeyCode: 17) {
            guard !event.isARepeat else { return }
            if hintVisible {
                hintBarView.pressKey(.text)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.hintBarView.releaseKey(.text)
                }
            }
            onToggleText?()
            return
        }
        switch Int(event.keyCode) {
        case 123: // Left arrow
            if !event.isARepeat && hintVisible { hintBarView.pressKey(.left) }
            let edges = shift ? edgeDetector.decrementSkip(.right) : edgeDetector.incrementSkip(.left)
            if let edges {
                showCrosshair(edges, at: crosshairView.cursorPosition, glides: true)
            }
        case 124: // Right arrow
            if !event.isARepeat && hintVisible { hintBarView.pressKey(.right) }
            let edges = shift ? edgeDetector.decrementSkip(.left) : edgeDetector.incrementSkip(.right)
            if let edges {
                showCrosshair(edges, at: crosshairView.cursorPosition, glides: true)
            }
        case 125: // Down arrow
            if !event.isARepeat && hintVisible { hintBarView.pressKey(.down) }
            let edges = shift ? edgeDetector.decrementSkip(.top) : edgeDetector.incrementSkip(.bottom)
            if let edges {
                showCrosshair(edges, at: crosshairView.cursorPosition, glides: true)
            }
        case 126: // Up arrow
            if !event.isARepeat && hintVisible { hintBarView.pressKey(.up) }
            let edges = shift ? edgeDetector.decrementSkip(.bottom) : edgeDetector.incrementSkip(.top)
            if let edges {
                showCrosshair(edges, at: crosshairView.cursorPosition, glides: true)
            }
        default:
            break
        }
    }

    override package func deactivate() {
        isActive = false
        finishLaunch()
        crosshairView.hideForDrag()
        if isHoveringSelection {
            isHoveringSelection = false
            CursorManager.shared.transitionBack()
            selectionManager.updateHover(at: .zero)
        }
        if isDragging {
            selectionManager.cancelDrag()
            isDragging = false
            CursorManager.shared.transitionBack()
        }
    }

    // MARK: - Multi-monitor Activation

    package func activate(firstMoveAlreadyReceived: Bool) {
        if firstMoveAlreadyReceived && !hasReceivedFirstMove {
            markFirstMoveReceived()
        }
        isActive = true
        crosshairView.showAfterDrag()

        initCursorPosition()
        let wp = lastCursorPosition
        let sp = screenPoint(from: wp)
        if let edges = edgeDetector.onMouseMoved(at: sp) {
            showCrosshair(edges, at: wp)
        }
        if hintBarView.superview != nil {
            hintBarView.updatePosition(cursorY: wp.y, screenHeight: screenBounds.height)
        }
    }

    // MARK: - Event Handling (Subclass-specific)

    // Route mouse events directly to the window, bypassing view hit-testing.
    // No subview in this overlay needs mouse events — handling them here
    // prevents views from silently consuming mouseDown (which caused an
    // intermittent bug where drags wouldn't start).
    override package func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:  mouseDown(with: event)
        case .leftMouseDragged: mouseDragged(with: event)
        case .leftMouseUp:    mouseUp(with: event)
        default: super.sendEvent(event)
        }
    }

    override package func mouseDown(with event: NSEvent) {
        onActivity?()
        finishLaunch()
        let windowPoint = event.locationInWindow
        trackCursor(to: windowPoint)
        let cp = windowPoint

        // Reset stale drag state — if mouseUp was never delivered (e.g., system stole the event),
        // isDragging could be stuck true, preventing new drags from starting correctly
        if isDragging {
            isDragging = false
            crosshairView.showAfterDrag()
            CursorManager.shared.transitionBack()
        }

        // Click on a hovered selection -> remove it and restore crosshair
        if let hovered = selectionManager.hitTest(cp), hovered.state == .hovered {
            selectionManager.removeSelection(hovered)
            if isHoveringSelection {
                isHoveringSelection = false
                CursorManager.shared.transitionBack()
            }
            // Restore crosshair at current position
            crosshairView.showAfterDrag()
            let appKitScreenPoint = screenPoint(from: windowPoint)
            if let edges = edgeDetector.onMouseMoved(at: appKitScreenPoint) {
                showCrosshair(edges, at: windowPoint)
            }
            return
        }

        // Start drag
        isDragging = true
        if isHoveringSelection {
            isHoveringSelection = false
            CursorManager.shared.transitionBack()
        }
        crosshairView.hideForDrag()
        selectionManager.startDrag(at: cp)
        CursorManager.shared.transitionToCrosshairDrag()
    }

    override package func mouseDragged(with event: NSEvent) {
        onActivity?()
        // The zoom lens follows the drag, showing its corner enlarged
        trackCursor(to: event.locationInWindow)
        selectionManager.updateLens(lens)
        if !isDragging { return }
        let windowPoint = event.locationInWindow
        selectionManager.updateDrag(to: windowPoint)
    }

    override package func mouseUp(with event: NSEvent) {
        onActivity?()
        trackCursor(to: event.locationInWindow)
        if !isDragging { return }
        isDragging = false

        let windowPoint = event.locationInWindow
        _ = selectionManager.endDrag(at: windowPoint, screenBounds: screenBounds)

        // Restore crosshair at current cursor position
        crosshairView.showAfterDrag()
        let appKitScreenPoint = screenPoint(from: windowPoint)
        if let edges = edgeDetector.onMouseMoved(at: appKitScreenPoint) {
            showCrosshair(edges, at: windowPoint)
        }

        // Hide system cursor again (custom crosshair takes over)
        CursorManager.shared.transitionBack()
    }

    override package func keyUp(with event: NSEvent) {
        guard hintBarView.superview != nil else { return }
        switch Int(event.keyCode) {
        case 123: hintBarView.releaseKey(.left)
        case 124: hintBarView.releaseKey(.right)
        case 125: hintBarView.releaseKey(.down)
        case 126: hintBarView.releaseKey(.up)
        default: break
        }
    }

    override package func flagsChanged(with event: NSEvent) {
        guard hintBarView.superview != nil else { return }
        if event.modifierFlags.contains(.shift) {
            hintBarView.pressKey(.shift)
        } else {
            hintBarView.releaseKey(.shift)
        }
    }

}
