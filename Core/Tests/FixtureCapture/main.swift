import AppKit
import ScreenCaptureKit
import WebKit

// Recaptures the test scenes for GraticuleCoreTests/Fixtures. Run it with capture.sh.
//
// Each scene is shown for a moment on the built-in display, drawn twice side by side (a web view
// on the left, an AppKit view on the right), and the screen is captured the way the app captures
// it. Only the scene's own pixels are kept: <scene>-web-builtin.png and <scene>-appkit-builtin.png,
// with the capture's bytes and color profile as they came.
setvbuf(stdout, nil, _IONBF, 0)
guard CommandLine.arguments.count > 1 else { print("usage: capture <output folder> [scene ...]"); exit(2) }
let outDir = URL(fileURLWithPath: CommandLine.arguments[1])
let wanted = Set(CommandLine.arguments.dropFirst(2))
let scenes = Scene.all.filter { wanted.isEmpty || wanted.contains($0.name) }
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

final class SceneView: NSView {
    var scene: Scene? { didSet { needsDisplay = true } }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let scene, let ctx = NSGraphicsContext.current?.cgContext else { return }
        scene.draw(in: ctx, baseScale: 1)
    }
}

final class Loader: NSObject, WKNavigationDelegate {
    var done: (() -> Void)?
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?(); done = nil }
}

@MainActor func run() async {
    // The built-in display is the wide-gamut one whose capture carries the dither the tests are about
    guard let screen = NSScreen.screens.first(where: {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID).map { CGDisplayIsBuiltin($0) != 0 } ?? false
    }), let mainHeight = NSScreen.screens.first?.frame.height else {
        print("No built-in display: the fixtures are captures of a MacBook's own screen")
        exit(1)
    }
    try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

    // Just under the overlay's level, above every other window, so nothing else gets into the capture
    let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    window.level = .init(rawValue: NSWindow.Level.statusBar.rawValue - 1)
    window.hasShadow = false
    window.isOpaque = true
    let web = WKWebView(), drawn = SceneView(), loader = Loader()
    window.contentView = NSView()
    window.contentView?.addSubview(web)
    window.contentView?.addSubview(drawn)
    web.navigationDelegate = loader

    for scene in scenes {
        let size = NSSize(width: scene.size.width * 2, height: scene.size.height)
        let origin = NSPoint(x: screen.visibleFrame.minX + 40, y: screen.visibleFrame.maxY - 40 - size.height)
        window.setFrame(NSRect(origin: origin, size: size), display: true)
        web.frame = NSRect(x: 0, y: 0, width: scene.size.width, height: scene.size.height)
        drawn.frame = NSRect(x: scene.size.width, y: 0, width: scene.size.width, height: scene.size.height)
        drawn.scene = scene
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            loader.done = { continuation.resume() }
            web.loadHTMLString(scene.html, baseURL: nil)
        }
        window.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(0.9))

        let frame = screen.frame
        let rect = CGRect(x: frame.minX, y: mainHeight - frame.maxY, width: frame.width, height: frame.height)
        guard let image = try? await SCScreenshotManager.captureImage(in: rect) else {
            print("\(scene.name): capture failed (Screen Recording allowed for this terminal?)")
            continue
        }
        let scale = CGFloat(image.width) / frame.width
        let shown = window.frame
        for (index, kind) in ["web", "appkit"].enumerated() {
            let crop = CGRect(x: (shown.minX - frame.minX + CGFloat(index) * scene.size.width) * scale, y: (frame.maxY - shown.maxY) * scale,
                              width: scene.size.width * scale, height: scene.size.height * scale)
            let url = outDir.appendingPathComponent("\(scene.name)-\(kind)-builtin.png")
            guard let piece = image.cropping(to: crop),
                  let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(destination, piece, nil)
            print(CGImageDestinationFinalize(destination) ? "wrote \(url.lastPathComponent)" : "could not write \(url.lastPathComponent)")
        }
    }
    window.orderOut(nil)
    exit(0)
}
Task { @MainActor in await run() }
app.run()
