#!/usr/bin/env swift
// Draw the DMG background and the README banner, in the app icon's and the overlay's style: thin lines on
// the loupe's polar grid, a scale engraved around a barrel, scattered lines snapping into a guide.
// Usage: scripts/make-art.swift            (from anywhere; writes into the repo)
import AppKit

let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

/// The same scatter every time, so regenerating doesn't change the pictures.
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state ^ (state >> 29)
    }
}

/// A y-down canvas in pixels.
final class Canvas {
    let context: CGContext
    let size: CGSize
    var ink: CGColor

    init(_ width: Int, _ height: Int, ink: CGColor) {
        context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        size = CGSize(width: width, height: height)
        self.ink = ink
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
    }

    func gradient(_ colors: [CGColor], in rect: CGRect) {
        context.saveGState()
        context.clip(to: rect)
        let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: rect.origin, end: CGPoint(x: rect.minX, y: rect.maxY), options: [])
        context.restoreGState()
    }

    func line(_ a: CGPoint, _ b: CGPoint, width: CGFloat = 2, alpha: CGFloat = 1, color: CGColor? = nil, dash: [CGFloat] = []) {
        context.setStrokeColor((color ?? ink).copy(alpha: alpha)!)
        context.setLineWidth(width)
        context.setLineDash(phase: 0, lengths: dash)
        context.strokeLineSegments(between: [a, b])
        context.setLineDash(phase: 0, lengths: [])
    }

    /// Rings and spokes around `center`, fading out toward `reach`.
    func polarGrid(_ center: CGPoint, spacing: CGFloat, from: CGFloat, reach: CGFloat, alpha: CGFloat, width: CGFloat = 1.5) {
        for radius in stride(from: from, through: reach, by: spacing) {
            context.setStrokeColor(ink.copy(alpha: alpha * pow(1 - radius / reach, 0.8))!)
            context.setLineWidth(width)
            context.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        }
        for i in 0..<48 where i % 2 == 0 || from > spacing * 2 {
            let angle = CGFloat(i) * .pi / 24, start = i % 4 == 0 ? from : from + spacing * 2
            for radius in stride(from: start, to: reach, by: spacing) {
                let (a, b) = (radius, min(reach, radius + spacing))
                line(CGPoint(x: center.x + cos(angle) * a, y: center.y + sin(angle) * a),
                     CGPoint(x: center.x + cos(angle) * b, y: center.y + sin(angle) * b), width: width, alpha: alpha * pow(1 - a / reach, 0.8))
            }
        }
    }

    /// A scale from `a` to `b` on a horizontal line, its ticks bunching up toward the ends.
    func barrel(from a: CGFloat, to b: CGFloat, y: CGFloat, quarter: Int, tick: (minor: CGFloat, major: CGFloat), alpha: CGFloat) {
        for i in -quarter...quarter {
            let angle = CGFloat(i) / CGFloat(quarter) * .pi / 2, x = (a + b) / 2 + sin(angle) * (b - a) / 2
            let isMajor = i % 3 == 0, half = (isMajor ? tick.major : tick.minor) / 2
            line(CGPoint(x: x, y: y - half), CGPoint(x: x, y: y + half), width: isMajor ? 3 : 2, alpha: alpha * (0.45 + 0.55 * cos(angle)))
        }
    }

    /// `ground` clears the lines behind the text.
    func text(_ string: String, at point: CGPoint, size: CGFloat, alpha: CGFloat, ground: CGColor? = nil) {
        let text = NSAttributedString(string: string, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor(cgColor: ink.copy(alpha: alpha)!)!,
        ])
        let bounds = text.size()
        let box = CGRect(x: point.x - bounds.width / 2, y: point.y - bounds.height / 2, width: bounds.width, height: bounds.height)
        if let ground {
            context.setFillColor(ground)
            context.fill(box.insetBy(dx: -6, dy: 0))
        }
        text.draw(at: box.origin)
    }

    func image(_ image: NSImage, in rect: CGRect) {
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    func write(_ path: String) {
        let url = repo.appendingPathComponent(path)
        let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        guard CGImageDestinationFinalize(destination) else {
            fputs("Can't write \(url.path)\n", stderr)
            exit(1)
        }
        print("Wrote \(path)")
    }
}

func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let blueGuide = rgb(0x4D80FF), orangeGuide = rgb(0xFF9933)

/// Pieces of a guide around `line`, scattered further the closer they are to `start`, already in it at the far end.
func scatter(_ canvas: Canvas, line: CGFloat, from start: CGFloat, to end: CGFloat, spread: CGFloat, vertical: Bool, color: CGColor, seed: UInt64,
             labels: Int, labelSize: CGFloat, settled: CGFloat = 0.72) {
    var random = Seeded(state: seed), at = start, labeled = 0
    let direction: CGFloat = end > start ? 1 : -1, total = abs(end - start)
    while abs(at - start) < total {
        let progress = abs(at - start) / total
        let length = min(total - abs(at - start), (34 + 90 * progress) * .random(in: 0.75...1.3, using: &random))
        let off = progress > settled ? 0 : spread * pow(1 - progress / settled, 1.3) * .random(in: 0.3...1, using: &random) * (Bool.random(using: &random) ? 1 : -1)
        let inset = off == 0 ? 0 : length * 0.18
        let (a, b) = (at + direction * inset, at + direction * (length - inset))
        let point = { (along: CGFloat, across: CGFloat) in vertical ? CGPoint(x: line + across, y: along) : CGPoint(x: along, y: line + across) }
        canvas.line(point(a, off), point(b, off), width: off == 0 ? 2 : [2, 3][Int.random(in: 0...1, using: &random)], alpha: 0.45 + 0.5 * progress, color: color)
        if abs(off) > spread * 0.3, labeled < labels {
            labeled += 1
            let side: CGFloat = off < 0 ? -1 : 1, middle = (a + b) / 2
            canvas.line(point(middle, side * 6), point(middle, off - side * 8), width: 1, alpha: 0.35)
            canvas.text((off < 0 ? "\u{2212}" : "+") + String(Int(abs(off) / 2)), at: point(middle, off + side * labelSize * 1.8), size: labelSize, alpha: 0.55)
        }
        at += direction * length
    }
}

// MARK: - DMG background

// 1200×864 for a 600×432pt window whose icons sit at (150, 200) and (450, 200): (300, 400) and (900, 400)
// here. The bottom 64px are bleed. Finder writes the icons' names in black in light mode and white in dark,
// at about y 570, so the ground there stays mid-light and empty.
do {
    let canvas = Canvas(1200, 864, ink: rgb(0x16264A))
    canvas.gradient([rgb(0xFBFCFE), rgb(0xE9EEF6)], in: CGRect(origin: .zero, size: canvas.size))
    let app = CGPoint(x: 300, y: 400), folder = CGPoint(x: 900, y: 400)
    canvas.polarGrid(app, spacing: 48, from: 144, reach: 980, alpha: 0.11)

    // The distance to drag, dimensioned as on a drawing
    for x in [app.x, folder.x] { canvas.line(CGPoint(x: x, y: 150), CGPoint(x: x, y: 268), width: 1.5, alpha: 0.35) }
    canvas.line(CGPoint(x: app.x, y: 170), CGPoint(x: 552, y: 170), alpha: 0.6)
    canvas.line(CGPoint(x: 648, y: 170), CGPoint(x: folder.x, y: 170), alpha: 0.6)
    for x in [app.x, folder.x] { canvas.line(CGPoint(x: x, y: 159), CGPoint(x: x, y: 181), alpha: 0.8) }
    let ground = rgb(0xF9FAFD)
    canvas.text("300 pt", at: CGPoint(x: 600, y: 170), size: 18, alpha: 0.7, ground: ground)
    canvas.text("X 0150", at: CGPoint(x: app.x, y: 128), size: 15, alpha: 0.5, ground: ground)
    canvas.text("X 0450", at: CGPoint(x: folder.x, y: 128), size: 15, alpha: 0.5, ground: ground)

    // A scale from the app to the folder, with the way to go
    let blue = rgb(0x2F6FE4)
    canvas.ink = blue
    canvas.barrel(from: 446, to: 706, y: 400, quarter: 9, tick: (14, 28), alpha: 0.95)
    canvas.context.setStrokeColor(blue)
    canvas.context.setLineWidth(4)
    canvas.context.setLineCap(.round)
    canvas.context.setLineJoin(.round)
    canvas.context.addLines(between: [CGPoint(x: 722, y: 386), CGPoint(x: 738, y: 400), CGPoint(x: 722, y: 414)])
    canvas.context.strokePath()
    canvas.context.setLineCap(.butt)

    // Where it lands: crop corners around the folder
    canvas.ink = rgb(0x16264A)
    let target = CGRect(x: 766, y: 282, width: 268, height: 236)
    for (x, dx) in [(target.minX, 1.0), (target.maxX, -1.0)] {
        for (y, dy) in [(target.minY, 1.0), (target.maxY, -1.0)] {
            canvas.line(CGPoint(x: x, y: y), CGPoint(x: x + 26 * dx, y: y), alpha: 0.5)
            canvas.line(CGPoint(x: x, y: y), CGPoint(x: x, y: y + 26 * dy), alpha: 0.5)
        }
    }
    // Both on one line
    scatter(canvas, line: 690, from: 600, to: 1200, spread: 46, vertical: false, color: orangeGuide, seed: 11, labels: 1, labelSize: 14)
    scatter(canvas, line: 690, from: 600, to: 0, spread: 46, vertical: false, color: orangeGuide, seed: 29, labels: 1, labelSize: 14)
    canvas.write("scripts/assets/dmg-background.png")
}

// MARK: - README banner

let icon = NSImage(contentsOf: repo.appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png"))!
for dark in [false, true] {
    let canvas = Canvas(2400, 929, ink: dark ? rgb(0xDCE8FF) : rgb(0x16264A))
    let frame = CGRect(x: 2, y: 2, width: 2396, height: 800), center = CGPoint(x: 1200, y: 722)
    let outline = CGPath(roundedRect: frame, cornerWidth: 48, cornerHeight: 48, transform: nil)
    canvas.context.saveGState()
    canvas.context.addPath(outline)
    canvas.context.clip()
    canvas.gradient(dark ? [rgb(0x10182B), rgb(0x16264F)] : [rgb(0xFFFFFF), rgb(0xE6EDF8)], in: frame)
    canvas.polarGrid(center, spacing: 64, from: 256, reach: 1420, alpha: dark ? 0.2 : 0.14, width: 2)

    // Measure: a scale on each side of the icon
    canvas.barrel(from: 150, to: 960, y: center.y, quarter: 15, tick: (18, 36), alpha: 0.9)
    canvas.barrel(from: 1440, to: 2250, y: center.y, quarter: 15, tick: (18, 36), alpha: 0.9)
    // Alignment Guides: lines falling into place above it
    scatter(canvas, line: center.x, from: 40, to: 520, spread: 230, vertical: true, color: blueGuide, seed: 5, labels: 5, labelSize: 22, settled: 0.56)
    canvas.context.restoreGState()

    canvas.context.addPath(outline)
    canvas.context.setStrokeColor(dark ? rgb(0x33436B) : rgb(0xD5DDEA))
    canvas.context.setLineWidth(4)
    canvas.context.strokePath()
    // The tile takes 824 of the icon's 1024px; it hangs over the frame's edge
    let side: CGFloat = 414 * 1024 / 824
    canvas.image(icon, in: CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side))
    canvas.write(dark ? "docs/banner-dark.png" : "docs/banner.png")
}
