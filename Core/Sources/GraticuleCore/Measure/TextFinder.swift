import CoreGraphics
import CoreText
import Foundation
import Vision

/// Finds where the text is in a screen capture, so Measure's lines can pass through it.
///
/// Vision's text recognition, used for its boxes only: what the text says is thrown away. The
/// boxes only say where text is: which pixels are its ink is read from the capture (`Ink`), which
/// also finds the small marks Vision has no word for, icons among them. All of it runs off the
/// main thread after the overlay is up.
package enum TextFinder {
    /// Vision shrinks a large image before reading it, and small text goes missing: read whole, a
    /// 5K screen loses a fifth of its text. So a capture is read in tiles no larger than this, in
    /// pixels (a MacBook's screen makes four).
    private static let largestTile = CGSize(width: 2600, height: 1700)
    /// Pixels a tile reaches into its neighbors, so a line on a seam is whole in one of them.
    private static let overlap: CGFloat = 80

    /// The tiles a capture is read in, in its pixels (top-left origin).
    package static func tiles(width: Int, height: Int) -> [CGRect] {
        guard width > 0, height > 0 else { return [] }
        let (w, h) = (CGFloat(width), CGFloat(height))
        let columns = Int((w / largestTile.width).rounded(.up)), rows = Int((h / largestTile.height).rounded(.up))
        var tiles: [CGRect] = []
        for row in 0..<rows {
            for column in 0..<columns {
                let left = column == 0 ? 0 : (CGFloat(column) * w / CGFloat(columns)).rounded() - overlap
                let right = column == columns - 1 ? w : (CGFloat(column + 1) * w / CGFloat(columns)).rounded() + overlap
                let top = row == 0 ? 0 : (CGFloat(row) * h / CGFloat(rows)).rounded() - overlap
                let bottom = row == rows - 1 ? h : (CGFloat(row + 1) * h / CGFloat(rows)).rounded() + overlap
                tiles.append(CGRect(x: left, y: top, width: right - left, height: bottom - top))
            }
        }
        return tiles
    }

    /// The boxes of the text in one tile of `image`, in the image's pixels (top-left origin).
    ///
    /// The tile is cut out and read on its own. Accurate recognition: the fast kind misses one
    /// line in ten. `RecognizeTextRequest` reads four tiles at once in the time the older
    /// `VNRecognizeTextRequest` takes for two.
    ///
    /// Detecting the language is what gets Arabic, Chinese, Japanese, Korean, Thai and Hindi
    /// boxed at all: left to its defaults Vision only finds Latin, Cyrillic and Greek letters.
    /// It costs a tile up to 0.1 s. Vision has no Hebrew.
    package static func boxes(in image: CGImage, tile: CGRect) async -> [CGRect] {
        guard let piece = image.cropping(to: tile) else { return [] }
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        guard let found = try? await request.perform(on: piece) else { return [] }
        return found.map { text in
            // Normalized to the tile, from its bottom left
            let box = text.boundingBox.cgRect
            return CGRect(x: tile.minX + box.minX * tile.width, y: tile.minY + (1 - box.maxY) * tile.height,
                          width: box.width * tile.width, height: box.height * tile.height)
        }
    }

    /// The boxes of all the text in `image`: its tiles, read at once.
    package static func boxes(in image: CGImage) async -> [CGRect] {
        await withTaskGroup(of: [CGRect].self) { group in
            for tile in tiles(width: image.width, height: image.height) {
                group.addTask { await boxes(in: image, tile: tile) }
            }
            var all: [CGRect] = []
            for await boxes in group { all += boxes }
            return all
        }
    }

    /// Seconds to wait for Vision before the small marks go out alone. It is normally done in
    /// half that.
    private static let alone = 0.6

    /// A search for what lines pass through, started by `find`. Cancel it when its masks are no
    /// longer wanted: none is handed over after that.
    package final class Search: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        fileprivate var readers: [Task<Void, Never>] = []
        fileprivate let pending = DispatchGroup()

        package func cancel() {
            lock.withLock { cancelled = true }
            for reader in readers { reader.cancel() }
        }

        package var isCancelled: Bool { lock.withLock { cancelled } }

        /// Returns once everything this search will hand over has been. For tests.
        package func finished() async {
            await withCheckedContinuation { continuation in
                pending.notify(queue: .main) { continuation.resume() }
            }
        }
    }

    /// One capture being read: its ink and its text, whichever comes first. Only touched on `queue`.
    private final class Reading: @unchecked Sendable {
        let queue: DispatchQueue
        var ink: Ink?
        var boxes: [CGRect]?
        var isDone = false

        init(_ index: Int) { queue = DispatchQueue(label: "graticule.ink.\(index)", qos: .userInitiated) }
    }

    /// Work out what lines pass through on each capture, in the background, and call `found` on
    /// the main thread with it: the capture's place in the list and its mask. Put the capture
    /// that matters most first.
    ///
    /// Each capture's ink is read (`Ink`) while Vision reads its text, and one mask comes of
    /// both: the small marks, and the letters of any size in Vision's boxes. The small marks go
    /// out alone first only if Vision is late, or isn't ready at all: while the system prepares
    /// its models (`prepare`), no request is made.
    ///
    /// The ink is read on a queue of its own, not in a task. A text request blocks its thread
    /// for as long as the models are being prepared, and as many of them as the Mac has cores
    /// stall every task in the app, the next capture included.
    package static func find(in captures: [(image: CGImage, pixels: Pixels)],
                             found: @escaping @MainActor (_ capture: Int, _ mask: TextMask) -> Void) -> Search {
        let search = Search()
        for (index, capture) in captures.enumerated() {
            let reading = Reading(index)
            search.pending.enter()
            @Sendable func handOver(_ mask: TextMask) {
                DispatchQueue.main.async {
                    guard !search.isCancelled else { return }
                    MainActor.assumeIsolated { found(index, mask) }
                }
            }
            // On the reading's queue: the mask of both, once both are there
            @Sendable func finish() {
                guard !reading.isDone, let boxes = reading.boxes else { return }
                if search.isCancelled {
                    reading.isDone = true
                } else if let ink = reading.ink {
                    reading.isDone = true
                    handOver(ink.text(in: boxes))
                } else {
                    return
                }
                // After the mask, so `finished` returns when it has been handed over
                DispatchQueue.main.async { search.pending.leave() }
            }
            reading.queue.async {
                let ink = Ink(capture.pixels)
                reading.ink = ink
                finish()
                guard !reading.isDone else { return }
                if !warm.isReady {
                    // Vision can't say anything yet, and may not for a minute
                    if !search.isCancelled { handOver(ink.text(in: [])) }
                } else {
                    reading.queue.asyncAfter(deadline: .now() + alone) {
                        if !reading.isDone, !search.isCancelled { handOver(ink.text(in: [])) }
                    }
                }
            }
            search.readers.append(Task.detached(priority: .userInitiated) {
                await warm.wait()
                let boxes = Task.isCancelled ? [] : await boxes(in: capture.image)
                reading.queue.async {
                    reading.boxes = boxes
                    finish()
                }
            })
        }
        return search
    }

    // MARK: - The system's models

    /// Whether the system has its text models ready for this app, and who is waiting for them.
    private final class Warm: @unchecked Sendable {
        private let lock = NSLock()
        private var state = State.cold
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private enum State { case cold, warming, ready }

        var isReady: Bool { lock.withLock { state == .ready } }

        /// Have the models prepared, if nobody has asked yet.
        func start() {
            let wasCold = lock.withLock { () -> Bool in
                guard state == .cold else { return false }
                state = .warming
                return true
            }
            guard wasCold else { return }
            Task.detached(priority: .utility) {
                await readSample()
                let waiting = self.lock.withLock { () -> [CheckedContinuation<Void, Never>] in
                    self.state = .ready
                    defer { self.waiting = [] }
                    return self.waiting
                }
                for continuation in waiting { continuation.resume() }
            }
        }

        /// Returns when the models are ready, without holding a thread meanwhile.
        func wait() async {
            start()
            await withCheckedContinuation { continuation in
                let isReady = lock.withLock { () -> Bool in
                    if state != .ready { waiting.append(continuation) }
                    return state == .ready
                }
                if isReady { continuation.resume() }
            }
        }
    }

    private static let warm = Warm()

    /// Have the system's text models ready for this app. Call at app launch.
    ///
    /// The system prepares a model the first time an app asks for it (and again after a macOS
    /// update): five of them for all the writing it can read, a minute and a half in all, 12
    /// seconds of it this app's CPU. A request made meanwhile doesn't return, and holds its
    /// thread: so this makes the one request that waits it out, a small image with a line in
    /// each kind of writing, and `find` makes none until it is back. From then on it takes half
    /// a second at launch, and what it loads is let go within half a minute.
    package static func prepare() {
        warm.start()
    }

    /// Read one small image with a line in each kind of writing that has a model of its own.
    private static func readSample() async {
        let lines = ["Graticule 123", "قياس المسافة بين الحواف", "测量边缘之间的距离", "ものさしで測ります", "가장자리 사이의 거리",
                     "วัดระยะระหว่างขอบ", "चालान महीने की पहली तारीख को", "Расстояние между краями", "Απόσταση μεταξύ των άκρων"]
        let (width, pitch) = (640, 64)
        guard let context = CGContext(data: nil, width: width, height: pitch * lines.count + 32, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let font = CTFontCreateUIFontForLanguage(.system, 32, nil) else { return }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        let attributes = [kCTFontAttributeName: font] as CFDictionary
        for (index, text) in lines.enumerated() {
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes)!)
            context.textPosition = CGPoint(x: 24, y: context.height - 56 - index * pitch)
            CTLineDraw(line, context)
        }
        guard let image = context.makeImage() else { return }
        _ = await boxes(in: image, tile: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
}
