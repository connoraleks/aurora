import MetalKit
import ReaderKit
import UIKit

/// Matches `CurlUniforms` in PageCurl.metal, field for field (96 bytes).
struct CurlUniforms {
    var background: SIMD4<Float>
    var sheen: SIMD4<Float>
    var viewSize: SIMD2<Float>
    var sheetSize: SIMD2<Float>
    var axisPoint: SIMD2<Float>
    var normal: SIMD2<Float>
    var radius: Float
    var spineX: Float
    var direction: Float
    var seeThrough: Float
    var shade: Float
    var backLift: Float
    var shadow: Float
    var shadowWidth: Float
}

/// Matches `QuadParams` in PageCurl.metal.
private struct QuadParams {
    var rect: SIMD4<Float>
    var options: SIMD4<Float>
}

/// How a turn looks on one theme. Light pages get a soft shadow and sheen, like paper; dark
/// pages get no added light at all.
struct CurlLighting: Equatable {
    var sheen: Float
    var shade: Float
    var backLift: Float
    var shadow: Float
    var seeThrough: Float

    init(theme: ReaderTheme) {
        if theme.isDark {
            // No sheen: any highlight reads as a glow on black. The back of the turning page
            // gets a faint paper tone, or on a pure black page it couldn't be seen at all;
            // the shader fades it out as the page lifts and lands, so a page at rest (and
            // the page it lands as) stays exactly as drawn.
            sheen = 0
            shade = 0.5
            backLift = 0.08
            shadow = 0.6
            seeThrough = 0.16
            #if DEBUG
            // `-curlBackLift 0.12` tries another strength (`-curlBackLift 0.0001`: none).
            let tried = UserDefaults.standard.float(forKey: "curlBackLift")
            if tried > 0 { backLift = tried }
            #endif
        } else {
            sheen = 0.16
            shade = 0.35
            backLift = 0
            shadow = 0.3
            seeThrough = 0.12
        }
    }
}

/// One page turn's pictures and where they sit on screen.
struct CurlScene {
    /// Screen x of the spine the sheet turns about.
    var spineX: CGFloat
    /// +1 when the sheet lies to the right of its spine, -1 when it lies to the left.
    var direction: CGFloat
    var sheetSize: CGSize
    /// The turning page as it lies flat.
    var front: MTLTexture
    /// The page printed on its back (a spread). Nil for a single page: blank paper.
    var back: MTLTexture?
    /// The page the sheet uncovers, and where it is.
    var under: (texture: MTLTexture, rect: CGRect)
    /// The facing page of a spread that stays put, if any.
    var still: (texture: MTLTexture, rect: CGRect)?
}

/// Draws page turns with Metal, so the lighting is ours (UIKit's page curl paints a white
/// sheen that glows on dark pages, and can't be changed). It shows only while a page turns;
/// the real pages are underneath, and take over when the turn ends.
@MainActor
final class PageCurlView: MTKView {
    var scene: CurlScene?
    var state = CurlState(axisPoint: CGPoint(x: 1e6, y: 0), normal: CGVector(dx: 1, dy: 0), radius: 0.5)
    var theme: ReaderTheme = .paper {
        didSet { if theme != oldValue { applyTheme() } }
    }

    private let commandQueue: MTLCommandQueue
    private let sheetPipeline: MTLRenderPipelineState
    private let quadPipeline: MTLRenderPipelineState
    private let depthState: MTLDepthStencilState
    private let gridBuffer: MTLBuffer
    private let indexBuffer: MTLBuffer
    private let indexCount: Int
    private let blank: MTLTexture
    private let loader: MTKTextureLoader
    private var lighting = CurlLighting(theme: .paper)

    /// Nil where Metal isn't available; the reader then falls back to UIKit's curl.
    init?(frame: CGRect, theme: ReaderTheme) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let library = device.makeDefaultLibrary(),
              let sheetVertex = library.makeFunction(name: "sheetVertex"),
              let sheetFragment = library.makeFunction(name: "sheetFragment"),
              let quadVertex = library.makeFunction(name: "quadVertex"),
              let quadFragment = library.makeFunction(name: "quadFragment")
        else { return nil }

        let samples = device.supportsTextureSampleCount(4) ? 4 : 1
        func pipeline(_ vertex: MTLFunction, _ fragment: MTLFunction) -> MTLRenderPipelineState? {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            descriptor.depthAttachmentPixelFormat = .depth32Float
            descriptor.rasterSampleCount = samples
            return try? device.makeRenderPipelineState(descriptor: descriptor)
        }
        let depth = MTLDepthStencilDescriptor()
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = true

        // The sheet as a grid, fine enough that the bend is smooth at any angle.
        let columns = 56
        let rows = 72
        var grid: [SIMD2<Float>] = []
        grid.reserveCapacity((columns + 1) * (rows + 1))
        for row in 0 ... rows {
            for column in 0 ... columns {
                grid.append(SIMD2(Float(column) / Float(columns), Float(row) / Float(rows)))
            }
        }
        var indices: [UInt32] = []
        indices.reserveCapacity(columns * rows * 6)
        for row in 0 ..< rows {
            for column in 0 ..< columns {
                let a = UInt32(row * (columns + 1) + column)
                let b = a + 1
                let c = a + UInt32(columns + 1)
                let d = c + 1
                indices += [a, c, b, b, c, d]
            }
        }

        let blankDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false)
        guard let sheet = pipeline(sheetVertex, sheetFragment),
              let quad = pipeline(quadVertex, quadFragment),
              let depthState = device.makeDepthStencilState(descriptor: depth),
              let gridBuffer = device.makeBuffer(bytes: grid, length: grid.count * MemoryLayout<SIMD2<Float>>.stride),
              let indexBuffer = device.makeBuffer(bytes: indices, length: indices.count * MemoryLayout<UInt32>.stride),
              let blank = device.makeTexture(descriptor: blankDescriptor)
        else { return nil }

        commandQueue = queue
        sheetPipeline = sheet
        quadPipeline = quad
        self.depthState = depthState
        self.gridBuffer = gridBuffer
        self.indexBuffer = indexBuffer
        indexCount = indices.count
        self.blank = blank
        loader = MTKTextureLoader(device: device)
        self.theme = theme
        super.init(frame: frame, device: device)

        colorPixelFormat = .bgra8Unorm
        depthStencilPixelFormat = .depth32Float
        sampleCount = samples
        framebufferOnly = true
        autoResizeDrawable = false
        // Drawn on demand, by the reader's display link while a page turns.
        isPaused = true
        enableSetNeedsDisplay = false
        preferredFramesPerSecond = 120
        isOpaque = true
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        applyTheme()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func applyTheme() {
        lighting = CurlLighting(theme: theme)
        let bg = theme.background
        clearColor = MTLClearColor(red: Double(bg.r), green: Double(bg.g), blue: Double(bg.b), alpha: 1)
        backgroundColor = bg.platformColor
    }

    // MARK: - Pictures of pages

    /// A picture of a page as it's drawn on screen, to turn. Draws the page if it hasn't been.
    func texture(of page: PageViewController, size: CGSize) -> MTLTexture? {
        page.prepare(size: size)
        let format = UIGraphicsImageRendererFormat()
        format.scale = displayScale
        format.opaque = true
        // Plain sRGB, so the colours match the pages exactly.
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            page.view.layer.render(in: context.cgContext)
        }
        guard let cgImage = image.cgImage else { return nil }
        return try? loader.newTexture(cgImage: cgImage, options: [
            .SRGB: false,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
        ])
    }

    // MARK: - Drawing

    /// Draws the current state now.
    func render() {
        guard scene != nil, bounds.width > 0, bounds.height > 0 else { return }
        let scale = displayScale
        if contentScaleFactor != scale { contentScaleFactor = scale }
        let pixels = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
        if drawableSize != pixels { drawableSize = pixels }
        draw()
    }

    private var displayScale: CGFloat {
        let scale = traitCollection.displayScale
        return scale > 0 ? scale : UIScreen.main.scale
    }

    override func draw(_ rect: CGRect) {
        guard let scene,
              let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let commands = commandQueue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        else { return }

        let bg = theme.background
        var uniforms = CurlUniforms(
            background: SIMD4(Float(bg.r), Float(bg.g), Float(bg.b), 1),
            sheen: SIMD4(1, 1, 1, lighting.sheen),
            viewSize: SIMD2(Float(bounds.width), Float(bounds.height)),
            sheetSize: SIMD2(Float(scene.sheetSize.width), Float(scene.sheetSize.height)),
            axisPoint: SIMD2(Float(state.axisPoint.x), Float(state.axisPoint.y)),
            normal: SIMD2(Float(state.normal.dx), Float(state.normal.dy)),
            radius: Float(state.radius),
            spineX: Float(scene.spineX),
            direction: Float(scene.direction),
            seeThrough: scene.back == nil ? lighting.seeThrough : 0,
            shade: lighting.shade,
            backLift: lighting.backLift,
            shadow: lighting.shadow,
            shadowWidth: Float(max(16, scene.sheetSize.width * 0.08))
        )

        encoder.setDepthStencilState(depthState)

        // The pages that don't move: the one uncovered (with the shadow) and a spread's other page.
        encoder.setRenderPipelineState(quadPipeline)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<CurlUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CurlUniforms>.stride, index: 0)
        var quads: [(MTLTexture, CGRect, Float)] = [(scene.under.texture, scene.under.rect, 1)]
        // A spread's facing page is shadowed too, once the turning page comes over onto it.
        if let still = scene.still { quads.append((still.texture, still.rect, 1)) }
        for (texture, rect, shadowed) in quads {
            var params = QuadParams(
                rect: SIMD4(Float(rect.minX), Float(rect.minY), Float(rect.width), Float(rect.height)),
                options: SIMD4(shadowed, 0, 0, 0)
            )
            encoder.setVertexBytes(&params, length: MemoryLayout<QuadParams>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        // The turning page.
        encoder.setRenderPipelineState(sheetPipeline)
        encoder.setVertexBuffer(gridBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<CurlUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<CurlUniforms>.stride, index: 0)
        encoder.setFragmentTexture(scene.front, index: 0)
        encoder.setFragmentTexture(scene.back ?? blank, index: 1)
        encoder.drawIndexedPrimitives(type: .triangle, indexCount: indexCount, indexType: .uint32, indexBuffer: indexBuffer, indexBufferOffset: 0)

        encoder.endEncoding()
        if presentsWithTransaction {
            // Shown in step with the Core Animation transaction (the curl view appearing).
            commands.commit()
            commands.waitUntilScheduled()
            drawable.present()
        } else {
            commands.present(drawable)
            commands.commit()
        }
    }
}
