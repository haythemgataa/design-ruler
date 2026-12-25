import CoreGraphics
import Foundation
import IOSurface
import Metal

/// Draws the zoom lens's glass on the GPU: every point of the circle looks up one pixel of the
/// screenshot, enlarged around the pixel under the cursor.
///
/// In the flat middle that lookup is exact. Toward the edge the glass curves down and the lookup
/// bends back toward the middle, as a thick lens does, with a highlight and a shade for depth and
/// a ring of ticks engraved just inside the edge. Nothing is averaged, so nothing blurs: the
/// system's glass material can't do this, it blurs whatever is under it.
///
/// It draws off screen into a surface that a layer then shows, never into a Metal layer of its
/// own: a drawable can be held back by the display and block the main thread (CLAUDE.md, section 18).
package final class LensRenderer {
    /// The lens's middle is the middle of the surface, on a pixel boundary: at a whole zoom every
    /// screenshot pixel then covers whole pixels of the lens.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Lens {
        float2 pageSize; float2 focus; float2 canvas;
        float radius; float zoom; float flat; float bend; float fringe; float depth;
        float ticks; float tickLength; float turn; float scale;
        float4 arms;
    };
    struct Vertex { float4 position [[position]]; };
    vertex Vertex lensVertex(uint id [[vertex_id]]) {
        float2 corner[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
        Vertex v; v.position = float4(corner[id], 0, 1); return v;
    }
    fragment float4 lensFragment(Vertex in [[stage_in]], texture2d<float> page [[texture(0)]], constant Lens &u [[buffer(0)]]) {
        constexpr sampler nearest(filter::nearest, address::clamp_to_edge);
        float2 f = in.position.xy - u.canvas * 0.5;                  // from the lens's middle, y down
        float d = length(f), r = d / u.radius;
        if (d > u.radius + 1.0) return float4(0.0);
        float2 n = d > 0.0 ? f / d : float2(0.0);
        float t = clamp((r - u.flat) / max(1.0 - u.flat, 0.001), 0.0, 1.0);   // 0 across the flat middle, 1 at the edge
        float g = t * t * (0.3 + 0.7 * t * t);                       // how hard the glass bends there
        float3 color;
        for (int k = 0; k < 3; k++) {                                // red, green and blue bend a little apart
            float bend = u.bend * (1.0 + u.fringe * float(k - 1));
            float2 q = f - n * bend * g * u.radius;
            float2 at = (u.focus + q / u.zoom) / u.pageSize;
            color[k] = page.sample(nearest, clamp(at, 0.0, 1.0))[k];
        }
        // Depth: a light from the upper left catches the near edge, a softer one the far edge; a shade sits inside
        float facing = dot(n, normalize(float2(-0.55, -0.83)));
        float shine = pow(t, 4.0) * (0.9 * pow(max(facing, 0.0), 1.4) + 0.4 * pow(max(-facing, 0.0), 2.2));
        float shade = t * (1.0 - t) * 4.0 * (0.35 + 0.65 * max(-facing, 0.0));
        color = color * (1.0 - 0.28 * u.depth * shade) + u.depth * shine * 0.85;
        float lip = smoothstep(u.radius - 1.5 * u.scale, u.radius, d);
        color = mix(color, color * 0.5 + 0.25, lip * min(u.depth, 1.0));
        // Ticks: they invert what is under them, so they show on any picture
        if (u.ticks > 0.5 && d > 1.0) {
            float per = 6.2831853 / u.ticks;
            float angle = atan2(n.y, n.x) + u.turn;
            float index = floor(angle / per + 0.5);
            float off = abs(angle - index * per) * d;                // pixels from the tick's line
            float quarter = u.ticks / 4.0;
            float inQuarter = (index + 0.5) - quarter * floor((index + 0.5) / quarter);
            float isLong = step(abs(inQuarter - 0.5), 0.25);
            float length = u.tickLength * u.scale * mix(0.55, 1.0, isLong);
            float outer = u.radius - 3.0 * u.scale;
            float along = step(outer - length, d) * step(d, outer);
            float tick = (1.0 - smoothstep(0.5 * u.scale - 0.5, 0.5 * u.scale + 0.5, off)) * along;
            // A line that runs to the rim (right, down, left, up) takes the place of the tick there:
            // on top of each other the two would cancel out
            float at = index * per - u.turn;
            for (int k = 0; k < 4; k++) {
                float apart = at - float(k) * 1.5707963;
                apart = abs(atan2(sin(apart), cos(apart)));
                tick *= mix(1.0, smoothstep(0.25 * per, 0.6 * per, apart), u.arms[k]);
            }
            color = mix(color, float3(1.0) - color, tick * 0.8);
        }
        float alpha = 1.0 - smoothstep(u.radius - 1.0, u.radius, d);
        return float4(color * alpha, alpha);
    }
    """

    /// Must match `struct Lens` in the shader, field for field.
    private struct Uniforms {
        var pageSize: SIMD2<Float>, focus: SIMD2<Float>, canvas: SIMD2<Float>
        var radius: Float, zoom: Float, flat: Float, bend: Float, fringe: Float, depth: Float
        var ticks: Float, tickLength: Float, turn: Float, scale: Float
        var arms: SIMD4<Float>
    }

    /// What every renderer shares. Compiling the shader takes about 160ms, so it happens once, off
    /// the main thread.
    private final class Kit {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let pipeline: MTLRenderPipelineState

        init?() {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
                  let library = try? device.makeLibrary(source: LensRenderer.source, options: nil) else { return nil }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "lensVertex")
            descriptor.fragmentFunction = library.makeFunction(name: "lensFragment")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }
            (self.device, self.queue, self.pipeline) = (device, queue, pipeline)
        }
    }
    private static let setup = DispatchQueue(label: "cv.haythem.graticule.lens", qos: .userInitiated)
    private static var kit: Kit?          // only touched on `setup`
    private static var kitFailed = false

    private let kit: Kit
    private let page: MTLTexture
    private let scale: CGFloat
    /// Two surfaces shown in turn: a layer only notices new contents when the object changes.
    private let targets: [(surface: IOSurface, texture: MTLTexture)]
    private var shown = 0

    /// The side of the square the lens is drawn in, in pixels and in points. Its middle is the lens's.
    package let pixelSide: Int
    package var side: CGFloat { CGFloat(pixelSide) / scale }

    /// Compile the shader now, in the background, so the first zoom doesn't wait for it.
    package static func warmUp() {
        setup.async {
            if kit == nil, !kitFailed {
                kit = Kit()
                kitFailed = kit == nil
            }
        }
    }

    /// Make a renderer for one screen's screenshot, off the main thread. `completion` runs on the
    /// main thread, with nil if this Mac can't do it (the lens then falls back to plain enlarged pixels).
    package static func make(for image: CGImage, scale: CGFloat, completion: @escaping (LensRenderer?) -> Void) {
        setup.async {
            if kit == nil, !kitFailed {
                kit = Kit()
                kitFailed = kit == nil
            }
            let renderer = kit.flatMap { LensRenderer(kit: $0, image: image, scale: scale) }
            DispatchQueue.main.async { completion(renderer) }
        }
    }

    private init?(kit: Kit, image: CGImage, scale: CGFloat) {
        guard let page = Self.texture(of: image, on: kit.device) else { return nil }
        self.kit = kit
        self.page = page
        self.scale = scale
        // Room for the largest lens and its soft edge; even, so the middle is a pixel boundary
        let side = Int((Lens.largestDiameter * scale).rounded(.up)) + 8
        pixelSide = side + side % 2

        var targets: [(IOSurface, MTLTexture)] = []
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: pixelSide, height: pixelSide, mipmapped: false)
        descriptor.usage = [.renderTarget]
        for _ in 0..<2 {
            guard let surface = IOSurface(properties: [.width: pixelSide, .height: pixelSide, .bytesPerElement: 4,
                                                       .pixelFormat: 0x4247_5241 as UInt32]),      // 'BGRA'
                  let texture = kit.device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0) else { return nil }
            // The screenshot's own colors, untouched: the layer must read them in the screenshot's color space
            if let space = image.colorSpace?.copyPropertyList() {
                surface.setAttachment(space, forKey: kIOSurfaceColorSpace as String)
            }
            targets.append((surface, texture))
        }
        self.targets = targets
    }

    /// The screenshot as a texture holding its bytes as they are, with no color conversion.
    private static func texture(of image: CGImage, on device: MTLDevice) -> MTLTexture? {
        var format: MTLPixelFormat?
        if image.bitsPerComponent == 8, image.bitsPerPixel == 32, image.colorSpace?.model == .rgb,
           !image.bitmapInfo.contains(.floatComponents), image.decode == nil {
            let alphaFirst = [.premultipliedFirst, .first, .noneSkipFirst].contains(image.alphaInfo)
            let alphaLast = [.premultipliedLast, .last, .noneSkipLast].contains(image.alphaInfo)
            if alphaFirst, image.byteOrderInfo == .order32Little { format = .bgra8Unorm }           // ScreenCaptureKit's layout
            if alphaLast, image.byteOrderInfo == .orderDefault || image.byteOrderInfo == .order32Big { format = .rgba8Unorm }
        }
        var data = format == nil ? nil : image.dataProvider?.data
        var bytesPerRow = image.bytesPerRow
        if data == nil {
            // Any other layout: redraw as BGRA in the image's own color space, which converts nothing
            var space = CGColorSpaceCreateDeviceRGB()
            if let own = image.colorSpace, own.model == .rgb, own.supportsOutput { space = own }
            bytesPerRow = image.width * 4
            guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                  let pixels = context.data else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            data = Data(bytes: pixels, count: bytesPerRow * image.height) as CFData
            format = .bgra8Unorm
        }
        guard let data, let format, CFDataGetLength(data) >= bytesPerRow * (image.height - 1) + image.width * 4 else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: image.width, height: image.height, mipmapped: false)
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0,
                        withBytes: CFDataGetBytePtr(data), bytesPerRow: bytesPerRow)
        return texture
    }

    /// Draw the glass for `lens` and return the surface to show. The lens's middle is the middle of
    /// the surface. `arms` says where a line runs to the rim, to leave the tick out there.
    /// Takes about 0.3ms; it waits for the GPU so the picture and the layers around it change together.
    package func draw(_ lens: Lens, arms: RimArms = RimArms()) -> IOSurface? {
        shown = (shown + 1) % targets.count
        let target = targets[shown]
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let buffer = kit.queue.makeCommandBuffer(), let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        // Only the lens's own square is shaded: the rest of the surface stays clear
        let reach = min(Int((lens.radius * scale).rounded(.up)) + 2, pixelSide / 2)
        encoder.setScissorRect(MTLScissorRect(x: pixelSide / 2 - reach, y: pixelSide / 2 - reach, width: reach * 2, height: reach * 2))

        var uniforms = Uniforms(
            pageSize: SIMD2(Float(page.width), Float(page.height)),
            // Counted from the top left, in screenshot pixels: whole or half, so exact in a Float
            focus: SIMD2(Float((lens.focus.x * scale * 2).rounded() / 2),
                         Float(((CGFloat(page.height) - lens.focus.y * scale) * 2).rounded() / 2)),
            canvas: SIMD2(Float(pixelSide), Float(pixelSide)),
            radius: Float(lens.radius * scale), zoom: Float(lens.zoom), flat: Float(LensLook.flatMiddle),
            bend: LensLook.bend, fringe: LensLook.colorFringe, depth: LensLook.depth,
            ticks: LensLook.ticks, tickLength: LensLook.tickLength, turn: Float(lens.turn), scale: Float(scale),
            arms: SIMD4(arms.right ? 1 : 0, arms.down ? 1 : 0, arms.left ? 1 : 0, arms.up ? 1 : 0))
        encoder.setRenderPipelineState(kit.pipeline)
        encoder.setFragmentTexture(page, index: 0)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        buffer.commit()
        buffer.waitUntilCompleted()
        return target.surface
    }
}
