import AppKit

/// Coordinator subclass for the Measure (pixel inspection) overlay command.
///
/// Manages EdgeDetector instances per screen and MeasureWindow creation.
open class MeasureCoordinator: OverlayCoordinator {
    public static let shared = MeasureCoordinator()

    private var countsBorders = true
    private var detectors: [ObjectIdentifier: EdgeDetector] = [:]

    /// `countsBorders`: Count 1px Borders. A box measures with its own 1px border; off, without any.
    public func run(hideHintBar: Bool, countsBorders: Bool) {
        self.countsBorders = countsBorders
        super.run(hideHintBar: hideHintBar)
    }

    override open func resetCommandState() {
        detectors.removeAll()
    }

    override open func captureAllScreens() -> [(screen: NSScreen, image: CGImage?)] {
        let captures = super.captureAllScreens()
        for (screen, image) in captures {
            let detector = EdgeDetector()
            detector.countsBorders = countsBorders
            if let image {
                detector.applyCapture(cgImage: image, screenFrame: CoordinateConverter.appKitRectToCG(screen.frame))
            }
            detectors[ObjectIdentifier(screen)] = detector
        }
        return captures
    }

    override open func createWindow(for screen: NSScreen, image: CGImage?, isCursorScreen: Bool, hideHintBar: Bool) -> NSWindow {
        let detector = detectors[ObjectIdentifier(screen)] ?? EdgeDetector()
        let measureWindow = MeasureWindow.create(
            for: screen,
            edgeDetector: detector,
            hideHintBar: isCursorScreen ? hideHintBar : true,
            screenshot: image
        )

        if let cgImage = image {
            measureWindow.setBackground(cgImage)
        }

        return measureWindow
    }

    override open func wireCallbacks(for window: NSWindow) {
        guard let measureWindow = window as? MeasureWindow else { return }
        measureWindow.onActivate = { [weak self] window in
            self?.activateWindow(window)
        }
        measureWindow.onRequestExit = { [weak self] in
            self?.handleExit()
        }
        measureWindow.onFirstMove = { [weak self] in
            self?.handleFirstMove()
        }
        measureWindow.onActivity = { [weak self] in
            self?.resetInactivityTimer()
        }
    }

    override open func activateWindow(_ window: NSWindow) {
        // Opening the overlay under the cursor also reports it as entered: it's already active, and
        // activating it again would show the crosshair the launch animation is still hiding
        let isAlreadyActive = window === activeWindow
        super.activateWindow(window)
        guard !isAlreadyActive, let measureWindow = window as? MeasureWindow else { return }
        measureWindow.activate(firstMoveAlreadyReceived: firstMoveReceived)
    }
}
