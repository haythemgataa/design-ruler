import CoreGraphics
import CoreText
import Foundation
import Vision

/// Finds where the text is in a screen capture, so Measure's lines can pass through it.
///
/// Vision's text recognition, used for its boxes only: what the text says is thrown away. It runs
/// off the main thread after the overlay is up, and hands over a tile's boxes as each is read.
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

    /// Read `captures` in the background, all their tiles at once, and call `found` on the main
    /// thread with each tile's boxes as it is done: the capture's place in the list, and the boxes
    /// in its pixels. Put the capture that matters most first. Cancel the task when its boxes are
    /// no longer wanted: `found` isn't called after that.
    package static func find(in captures: [CGImage], found: @escaping @MainActor (_ capture: Int, _ boxes: [CGRect]) -> Void) -> Task<Void, Never> {
        Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: (Int, [CGRect]).self) { group in
                for (index, image) in captures.enumerated() {
                    for tile in tiles(width: image.width, height: image.height) {
                        group.addTask { (index, await boxes(in: image, tile: tile)) }
                    }
                }
                for await (index, boxes) in group {
                    if Task.isCancelled { break }
                    if !boxes.isEmpty { await found(index, boxes) }
                }
            }
        }
    }

    /// Read one small image, so the system has its text models ready for this app.
    ///
    /// The system prepares a model the first time an app asks for it (and again after a macOS
    /// update): five of them for all the writing it can read, a minute and a half in all, 12
    /// seconds of it this app's CPU. Until one is ready nothing it reads is found. Done here, at
    /// app launch and in the background, that is over before an overlay needs it. From then on
    /// this takes half a second, and what it loads is let go within half a minute.
    package static func prepare() {
        Task.detached(priority: .utility) {
            // A line in each kind of writing with a model of its own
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
}
