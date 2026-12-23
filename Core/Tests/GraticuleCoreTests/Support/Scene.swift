import CoreGraphics
import Foundation

// A test page: boxes on a background, in points with a top-left origin (the capture's own
// coordinates). The same scene draws in code (`bitmap`), as HTML (`html`, for a web view) and
// into a view (`draw`), so one list of right answers covers images made three ways.
// No dependency on GraticuleCore: the capture tool that makes the fixtures compiles this file too.

struct RGB: Equatable {
    var r: Int, g: Int, b: Int
    var a: Double = 1

    init(_ r: Int, _ g: Int, _ b: Int, _ a: Double = 1) {
        (self.r, self.g, self.b, self.a) = (r, g, b, a)
    }

    static func gray(_ v: Int) -> RGB { RGB(v, v, v) }
    static let white = RGB(255, 255, 255)

    var cgColor: CGColor {
        CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
    }
    var css: String { "rgba(\(r),\(g),\(b),\(a))" }
}

enum Fill {
    case solid(RGB)
    case vertical(RGB, RGB)     // top to bottom
    case horizontal(RGB, RGB)   // left to right
    case diagonal(RGB, RGB)     // top-left to bottom-right; square boxes only (CSS angles differ otherwise)
}

struct Shadow {
    var dx: CGFloat = 0
    var dy: CGFloat
    var blur: CGFloat           // CSS blur radius
    var color: RGB
}

struct Box {
    var rect: CGRect            // the border box
    var fill: Fill
    var border: (width: CGFloat, color: RGB)? = nil     // inside the rect, as CSS draws it
    var radius: CGFloat = 0
    var shadow: Shadow? = nil

    init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: Fill,
         border: (width: CGFloat, color: RGB)? = nil, radius: CGFloat = 0, shadow: Shadow? = nil) {
        rect = CGRect(x: x, y: y, width: w, height: h)
        (self.fill, self.border, self.radius, self.shadow) = (fill, border, radius, shadow)
    }
}

/// Count 1px Borders, as the Measure tab names its three modes.
enum Borders: String, CaseIterable { case never, always, smart }

struct Reading: Equatable, CustomStringConvertible {
    var w: Int, h: Int
    init(_ w: Int, _ h: Int) { (self.w, self.h) = (w, h) }
    var description: String { "\(w) × \(h)" }
}

enum Topic: String { case flat, border, gradient, shadow }

/// What a case needs from the image before its reading can be right.
enum Needs {
    /// Undithered pixels: its edge is under 4 levels, as large as a wide-gamut display's dither.
    case cleanPixels
    /// Two pixels per point: it is half a point wide.
    case retina
}

/// Hovering at `at` should read `expect` under each mode.
struct Probe {
    var name: String
    var topic: Topic
    var at: CGPoint
    var expect: [Borders: Reading]
    var needs: Needs? = nil

    func needing(_ needs: Needs) -> Probe {
        var copy = self
        copy.needs = needs
        return copy
    }

    /// The same reading in every mode.
    init(_ name: String, _ topic: Topic, at x: CGFloat, _ y: CGFloat, _ w: Int, _ h: Int) {
        self.init(name, topic, at: x, y, never: Reading(w, h), always: Reading(w, h), smart: Reading(w, h))
    }

    init(_ name: String, _ topic: Topic, at x: CGFloat, _ y: CGFloat, never: Reading, always: Reading, smart: Reading) {
        (self.name, self.topic, at) = (name, topic, CGPoint(x: x, y: y))
        expect = [.never: never, .always: always, .smart: smart]
    }
}

/// Dragging out `rect` should snap to `expect`.
struct Drag {
    var name: String
    var topic: Topic
    var rect: CGRect
    var expect: [Borders: Reading]

    init(_ name: String, _ topic: Topic, around target: CGRect, margin: CGFloat = 10,
         never: Reading, always: Reading, smart: Reading) {
        (self.name, self.topic, rect) = (name, topic, target.insetBy(dx: -margin, dy: -margin))
        expect = [.never: never, .always: always, .smart: smart]
    }

    init(_ name: String, _ topic: Topic, around target: CGRect, margin: CGFloat = 10, _ w: Int, _ h: Int) {
        self.init(name, topic, around: target, margin: margin,
                  never: Reading(w, h), always: Reading(w, h), smart: Reading(w, h))
    }
}

struct Scene {
    var name: String
    var size: CGSize
    var background: [Box]       // page areas, drawn first
    var boxes: [Box]
    var probes: [Probe]
    var drags: [Drag] = []
    var needs: [Needs] = []     // what every case in it needs from the image

    // MARK: - Drawn in code

    /// Draw into `ctx`, whose user space is points with a top-left origin. `baseScale` is the size
    /// of a point in the context's base space, which is what shadow offsets and blurs are given in:
    /// the pixel scale for a bitmap, 1 for a view.
    func draw(in ctx: CGContext, baseScale: CGFloat) {
        for box in background + boxes {
            let path = CGPath(roundedRect: box.rect, cornerWidth: box.radius, cornerHeight: box.radius, transform: nil)
            if let shadow = box.shadow {
                ctx.saveGState()
                // Base space has y up; the scene has y down
                ctx.setShadow(offset: CGSize(width: shadow.dx * baseScale, height: -shadow.dy * baseScale),
                              blur: shadow.blur * baseScale, color: shadow.color.cgColor)
                ctx.addPath(path)
                ctx.setFillColor(RGB.white.cgColor)
                ctx.fillPath()
                ctx.restoreGState()
            }
            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let r = box.rect
            switch box.fill {
            case .solid(let c):
                ctx.setFillColor(c.cgColor)
                ctx.fill(r)
            case .vertical(let a, let b):
                Self.gradient(ctx, a, b, from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.minX, y: r.maxY))
            case .horizontal(let a, let b):
                Self.gradient(ctx, a, b, from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.minY))
            case .diagonal(let a, let b):
                Self.gradient(ctx, a, b, from: CGPoint(x: r.minX, y: r.minY), to: CGPoint(x: r.maxX, y: r.maxY))
            }
            if let border = box.border {
                let inset = border.width / 2
                let inner = CGPath(roundedRect: r.insetBy(dx: inset, dy: inset),
                                   cornerWidth: max(box.radius - inset, 0), cornerHeight: max(box.radius - inset, 0), transform: nil)
                ctx.addPath(inner)
                ctx.setStrokeColor(border.color.cgColor)
                ctx.setLineWidth(border.width)
                ctx.strokePath()
            }
            ctx.restoreGState()
        }
    }

    private static func gradient(_ ctx: CGContext, _ a: RGB, _ b: RGB, from: CGPoint, to: CGPoint) {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let gradient = CGGradient(colorsSpace: space, colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: from, end: to, options: [])
    }

    /// The scene as an sRGB image at `scale` pixels per point: a screenshot with no capture in it.
    ///
    /// `dither` adds what a wide-gamut display's capture adds to anything an AppKit view draws:
    /// the exact color plus up to a level of triangular noise, rounded to 8 bits. A flat 204 comes
    /// out 203 or 205 one time in eight each, as measured on a MacBook Pro's display. The same
    /// seed gives the same image.
    func image(scale: Int, dither seed: UInt64? = nil) -> CGImage {
        let w = Int(size.width) * scale, h = Int(size.height) * scale
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        func render(bits: Int, order: CGBitmapInfo) -> CGContext {
            let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: bits, bytesPerRow: w * bits / 2, space: space,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | order.rawValue)!
            ctx.translateBy(x: 0, y: CGFloat(h))
            ctx.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            draw(in: ctx, baseScale: CGFloat(scale))
            return ctx
        }
        guard let seed else { return render(bits: 8, order: []).makeImage()! }

        // Drawn at 16 bits a channel so the dither works on the exact color, as the display's does
        let deep = render(bits: 16, order: .byteOrder16Little)
        let exact = deep.data!.bindMemory(to: UInt16.self, capacity: w * h * 4)
        var state = seed
        func random() -> Double {   // SplitMix64, 0..<1
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        var pixels = [UInt8](repeating: 255, count: w * h * 4)
        for i in 0..<(w * h * 4) where i % 4 != 3 {
            let level = Double(exact[i]) / 257 + 0.5 + random() - random()
            pixels[i] = UInt8(max(0, min(255, level.rounded(.down))))
        }
        return pixels.withUnsafeMutableBytes { buffer in
            CGContext(data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        }
    }

    // MARK: - As a web page

    var html: String {
        func css(_ fill: Fill) -> String {
            switch fill {
            case .solid(let c): return c.css
            case .vertical(let a, let b): return "linear-gradient(to bottom, \(a.css), \(b.css))"
            case .horizontal(let a, let b): return "linear-gradient(to right, \(a.css), \(b.css))"
            case .diagonal(let a, let b): return "linear-gradient(135deg, \(a.css), \(b.css))"
            }
        }
        func n(_ v: CGFloat) -> String { v == v.rounded() ? "\(Int(v))" : "\(v)" }
        var body = ""
        for box in background + boxes {
            var style = "left:\(n(box.rect.minX))px;top:\(n(box.rect.minY))px;width:\(n(box.rect.width))px;height:\(n(box.rect.height))px;background:\(css(box.fill));"
            if let border = box.border { style += "border:\(n(border.width))px solid \(border.color.css);" }
            if box.radius > 0 { style += "border-radius:\(n(box.radius))px;" }
            if let s = box.shadow { style += "box-shadow:\(n(s.dx))px \(n(s.dy))px \(n(s.blur))px \(s.color.css);" }
            body += "<div style=\"\(style)\"></div>\n"
        }
        return """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html,body{margin:0;overflow:hidden}
        body{width:\(n(size.width))px;height:\(n(size.height))px;position:relative}
        div{position:absolute;box-sizing:border-box}
        </style></head><body>
        \(body)</body></html>
        """
    }
}
