#!/usr/bin/env swift
// Build the app icon and the in-app icons from the square Blender renders.
// Usage: scripts/make-app-icon.swift <large.png> <small.png> <tiny.png> <Assets.xcassets>
// The three renders are the same loupe with less detail as it shrinks: large from 128px up, small at
// 32 and 64px, tiny at 16px. Each is cut to the macOS icon tile and gets its shadow here.
import AppKit

guard CommandLine.arguments.count == 5 else {
    fputs("Usage: make-app-icon.swift <large.png> <small.png> <tiny.png> <Assets.xcassets>\n", stderr)
    exit(1)
}
let paths = Array(CommandLine.arguments.dropFirst())
let catalog = URL(fileURLWithPath: paths[3])

func render(_ path: String) -> CGImage {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fputs("Can't read \(path)\n", stderr)
        exit(1)
    }
    return image
}
let (large, small, tiny) = (render(paths[0]), render(paths[1]), render(paths[2]))

/// The tile's outline: a superellipse, |x|⁵ + |y|⁵ = 1.
func tilePath(_ rect: CGRect) -> CGPath {
    let path = CGMutablePath()
    let steps = 720
    for i in 0..<steps {
        let t = 2 * CGFloat.pi * CGFloat(i) / CGFloat(steps)
        let x = copysign(pow(abs(cos(t)), 0.4), cos(t)), y = copysign(pow(abs(sin(t)), 0.4), sin(t))
        let point = CGPoint(x: rect.midX + x * rect.width / 2, y: rect.midY + y * rect.height / 2)
        i == 0 ? path.move(to: point) : path.addLine(to: point)
    }
    path.closeSubpath()
    return path
}

func canvas(_ size: Int) -> CGContext {
    CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
              space: CGColorSpace(name: CGColorSpace.sRGB)!,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
}

/// `image` cut to a tile of `tile` pixels, centered in a canvas of `size` (a power of two). Composed at
/// 1024px, then each output pixel averages a whole block of it: Core Graphics' own scaling blurs the
/// small sizes and shifts them by up to a pixel.
func write(_ image: CGImage, size: Int, tile: Int, shadow: Bool, to url: URL) {
    let factor = 1024 / size
    let full = canvas(1024)
    let inset = CGFloat((size - tile) * factor) / 2
    let rect = CGRect(x: inset, y: inset, width: CGFloat(tile * factor), height: CGFloat(tile * factor))
    let path = tilePath(rect)
    if shadow {
        full.saveGState()
        full.setShadow(offset: CGSize(width: 0, height: -11), blur: 36, color: CGColor(gray: 0, alpha: 0.35))
        full.addPath(path)
        full.fillPath()
        full.restoreGState()
        // Only the shadow stays: the black tile that cast it would darken the edge
        full.setBlendMode(.clear)
        full.addPath(path)
        full.fillPath()
        full.setBlendMode(.normal)
    }
    full.addPath(path)
    full.clip()
    full.interpolationQuality = .high
    full.draw(image, in: rect)

    let output = canvas(size)
    let (from, to) = (full.data!.assumingMemoryBound(to: UInt8.self), output.data!.assumingMemoryBound(to: UInt8.self))
    for y in 0..<size {
        for x in 0..<size {
            for channel in 0..<4 {
                var sum = 0
                for row in y * factor..<(y + 1) * factor {
                    for column in x * factor..<(x + 1) * factor { sum += Int(from[(row * 1024 + column) * 4 + channel]) }
                }
                to[(y * size + x) * 4 + channel] = UInt8((sum + factor * factor / 2) / (factor * factor))
            }
        }
    }

    let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, output.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else {
        fputs("Can't write \(url.path)\n", stderr)
        exit(1)
    }
}

// The tile takes 824 of 1024px, rounded to stay centered on whole pixels. At 16px it grows to 14px
// and drops the shadow, or the loupe gets too small to read
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = points * scale
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let tile = size == 16 ? 14 : 2 * Int(Double(size) * 412 / 1024 + 0.499)
        write(size == 16 ? tiny : size <= 64 ? small : large, size: size, tile: tile, shadow: size > 16,
              to: catalog.appendingPathComponent("AppIcon.appiconset/\(name)"))
    }
}

// In the app (AssetIcon) the tile fills the image, and small uses get the small render
write(large, size: 256, tile: 256, shadow: false,
      to: catalog.appendingPathComponent("GraticuleIcon.imageset/graticule-icon.png"))
write(small, size: 256, tile: 256, shadow: false,
      to: catalog.appendingPathComponent("GraticuleIconSmall.imageset/graticule-icon-small.png"))
