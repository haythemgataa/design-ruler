import AppKit

/// Coordinator subclass for the Measure (pixel inspection) overlay command.
///
/// Manages EdgeDetector instances per screen and MeasureWindow creation, and has the text on
/// every screen found once the overlay is up.
open class MeasureCoordinator: OverlayCoordinator {
    public static let shared = MeasureCoordinator()

    private var countsBorders = true
    /// Lines Pass Through Text, for every screen. A session starts with what `run` was given;
    /// T switches it until the session ends.
    private var passesThroughText = true
    private var detectors: [ObjectIdentifier: EdgeDetector] = [:]
    private var captured: [(screen: NSScreen, image: CGImage)] = []
    /// Looking for text in this session's captures. A later session's boxes must never reach
    /// this one's windows, so each search carries its session's number.
    private var textSearch: TextFinder.Search?
    private var textSession = 0

    /// `countsBorders`: Count 1px Borders. A box measures with its own 1px border; off, without any.
    /// `passesThroughText`: Lines Pass Through Text. A line runs through text to the edge of what
    /// the text sits in; off, it stops at the text.
    public func run(hideHintBar: Bool, countsBorders: Bool, passesThroughText: Bool = true) {
        self.countsBorders = countsBorders
        self.passesThroughText = passesThroughText
        super.run(hideHintBar: hideHintBar)
        // The overlay is up: nothing at launch waits for the text
        if isSessionActive { findText() }
    }

    /// Have the system's text models ready before the first overlay needs them. Call once at app
    /// launch: the first time after an install or a macOS update it takes a minute and a half, in
    /// the background (`TextFinder.prepare`).
    public static func prepareTextFinding() {
        TextFinder.prepare()
    }

    override open func resetCommandState() {
        detectors.removeAll()
        captured.removeAll()
    }

    override open func captureAllScreens() -> [(screen: NSScreen, image: CGImage?)] {
        let captures = super.captureAllScreens()
        for (screen, image) in captures {
            let detector = EdgeDetector()
            detector.countsBorders = countsBorders
            detector.passesThroughText = passesThroughText
            if let image {
                detector.applyCapture(cgImage: image, screenFrame: CoordinateConverter.appKitRectToCG(screen.frame))
                captured.append((screen, image))
            }
            detectors[ObjectIdentifier(screen)] = detector
        }
        return captures
    }

    // MARK: - Text

    /// Work out what lines pass through on every screen, the cursor's first: its text and its
    /// icons. Each screen's window gets it a few tenths of a second after launch.
    private func findText() {
        let cursorScreen = (cursorWindow as? OverlayWindowProtocol)?.targetScreen
        let ordered = captured.filter { $0.screen === cursorScreen } + captured.filter { $0.screen !== cursorScreen }
        let screens = ordered.compactMap { capture in
            detectors[ObjectIdentifier(capture.screen)]?.pixels.map { (screen: capture.screen, image: capture.image, pixels: $0) }
        }
        textSession += 1
        let session = textSession
        textSearch = TextFinder.find(in: screens.map { ($0.image, $0.pixels) }) { [weak self] index, mask in
            guard let self, self.isSessionActive, self.textSession == session else { return }
            let screen = screens[index].screen
            let window = self.windows.first { ($0 as? MeasureWindow)?.targetScreen === screen }
            (window as? MeasureWindow)?.setText(mask)
        }
    }

    /// T: lines pass through text, or stop at it, on every screen.
    private func toggleText() {
        passesThroughText.toggle()
        for detector in detectors.values { detector.passesThroughText = passesThroughText }
        for window in windows { (window as? MeasureWindow)?.textPassingChanged() }
    }

    override public func handleExit() {
        // The session can end before its text is found
        textSearch?.cancel()
        textSearch = nil
        textSession += 1
        captured.removeAll()
        super.handleExit()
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
        measureWindow.onToggleText = { [weak self] in
            self?.toggleText()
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
