import AppKit
import ScreenCaptureKit

/// Shared screen capture utility returning CGImages.
/// Used by both Measure (images wrapped into ColorMap) and AlignmentGuides (background only).
package enum ScreenCapture {
    /// Capture every screen in `screens`, returning one image per screen in the same order
    /// (nil where that screen could not be captured).
    ///
    /// Concurrent per-screen ScreenCaptureKit screenshots. Blocks the calling thread until done,
    /// capped at 5 seconds for the whole batch so a stalled ScreenCaptureKit (e.g. system under
    /// load) can't freeze launch; screens not captured by then come back nil.
    package static func captureScreens(_ screens: [NSScreen]) -> [CGImage?] {
        // Read AppKit state here on the calling (main) thread; the capture task runs off-main.
        // CG global coords, what captureImage(in:) takes
        let rects = screens.map { CoordinateConverter.appKitRectToCG($0.frame) }
        let results = CaptureResults(count: screens.count)
        let semaphore = DispatchSemaphore(value: 0)

        // Detached: the calling thread is blocked on the semaphore, so the task must never
        // need the main actor. userInitiated: the (user-interactive) main thread is waiting on it.
        Task.detached(priority: .userInitiated) {
            defer { semaphore.signal() }
            await withTaskGroup(of: (Int, CGImage?).self) { group in
                for (index, rect) in rects.enumerated() {
                    group.addTask { (index, await capture(rect)) }
                }
                for await result in group {
                    results.set(result.0, result.1)
                }
            }
        }

        _ = semaphore.wait(timeout: .now() + 5)
        return results.snapshot()
    }

    /// One screen as it looks, without the cursor: its rect, which matches screencapture. A display
    /// filter (`SCContentFilter(display:…)`) would leave out window shadows and the menu bar's
    /// backdrop, whatever `ignoreShadowsDisplay` says.
    private static func capture(_ rect: CGRect) async -> CGImage? {
        try? await SCScreenshotManager.captureImage(in: rect)
    }
}

/// Lock-protected result slots. After a timeout the capture task may still finish and write
/// here; nobody reads it any more, but the lock keeps that late write race-free.
private final class CaptureResults: @unchecked Sendable {
    private let lock = NSLock()
    private var images: [CGImage?]

    init(count: Int) {
        images = Array(repeating: nil, count: count)
    }

    func set(_ index: Int, _ image: CGImage?) {
        lock.lock()
        images[index] = image
        lock.unlock()
    }

    func snapshot() -> [CGImage?] {
        lock.lock()
        defer { lock.unlock() }
        return images
    }
}
