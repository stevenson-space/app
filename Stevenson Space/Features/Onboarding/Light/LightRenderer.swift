import CoreMotion
import MetalKit

/// Draws the stage: motes and glows add up in a half-float texture, two blurs
/// of it make the bloom, and a last pass tone-maps the three to the screen.
final class LightRenderer: NSObject, MTKViewDelegate {
    private struct Pipelines {
        let motes, stars, glow, blur, composite: any MTLRenderPipelineState
    }

    private struct Targets {
        let size: CGSize
        let scene: any MTLTexture
        let near: [any MTLTexture]
        let far: [any MTLTexture]
    }

    private static let moteCount = 60_000
    private static let starCount = 4_000
    private static let sceneFormat = MTLPixelFormat.rgba16Float

    private let stage: LightStage
    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let motion = CMMotionManager()
    private var pipelines: Pipelines?
    private var targets: Targets?
    private var glyphs: [LightForm.Glyph: any MTLBuffer] = [:]
    /// Bound where a form has no glyph; the shader never reads it then.
    private let blank: any MTLBuffer

    init?(stage: LightStage) {
        let length = Self.moteCount * MemoryLayout<LightGlyphPoint>.stride
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue(),
              let blank = device.makeBuffer(length: length) else { return nil }
        self.stage = stage
        self.device = device
        self.queue = queue
        self.blank = blank
        super.init()
        stage.sampleGlyph = { [weak self] in await self?.prepare($0) }
    }

    func setTiltEnabled(_ enabled: Bool) {
        guard enabled != motion.isDeviceMotionActive else { return }
        if enabled {
            guard motion.isDeviceMotionAvailable else { return }
            motion.deviceMotionUpdateInterval = 1 / 60
            motion.startDeviceMotionUpdates()
        } else {
            motion.stopDeviceMotionUpdates()
        }
    }

    isolated deinit {
        motion.stopDeviceMotionUpdates()
    }

    // MARK: - Getting ready

    /// Builds the pipelines off the main thread, all at once, along with the
    /// digits of the countdown. Nothing is drawn until then. The bell follows
    /// without being waited for, so that it is ready when its scene comes up.
    func prepare(drawableFormat: MTLPixelFormat) async throws {
        guard pipelines == nil, let library = device.makeDefaultLibrary() else { return }
        async let three: Void = prepare(LightForm.Glyph(text: "3", kind: .digit))
        async let two: Void = prepare(LightForm.Glyph(text: "2", kind: .digit))
        async let one: Void = prepare(LightForm.Glyph(text: "1", kind: .digit))
        async let motes = pipeline("moteVertex", "moteFragment", in: library, format: Self.sceneFormat, adds: true)
        async let stars = pipeline("starVertex", "moteFragment", in: library, format: Self.sceneFormat, adds: true)
        async let glow = pipeline("screenVertex", "glowFragment", in: library, format: Self.sceneFormat)
        async let blur = pipeline("screenVertex", "blurFragment", in: library, format: Self.sceneFormat)
        async let composite = pipeline("screenVertex", "compositeFragment", in: library, format: drawableFormat)
        pipelines = try await Pipelines(motes: motes, stars: stars, glow: glow, blur: blur, composite: composite)
        _ = await (three, two, one)
        if let bell = LightForm.bell.glyph { Task { await prepare(bell) } }
    }

    private func pipeline(_ vertex: String, _ fragment: String, in library: any MTLLibrary,
                          format: MTLPixelFormat, adds: Bool = false) async throws -> any MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        let color = descriptor.colorAttachments[0]!
        color.pixelFormat = format
        color.isBlendingEnabled = adds
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        return try await device.makeRenderPipelineState(descriptor: descriptor)
    }

    private func prepare(_ glyph: LightForm.Glyph) async {
        guard glyphs[glyph] == nil else { return }
        let points = await glyph.points(count: Self.moteCount)
        glyphs[glyph] = device.makeBuffer(bytes: points, length: points.count * MemoryLayout<LightGlyphPoint>.stride)
    }

    // MARK: - Drawing

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        // Frames that never reach the screen are never handed back, and waiting
        // for another would hold up the main thread, and Home, for a second.
        guard !stage.isOut else { return }
        // Gravity is measured along the phone. Held any other way than upright,
        // it pulls along the wrong axis, so the light faces front.
        let isUpright = view.window?.windowScene?.effectiveGeometry.interfaceOrientation == .portrait
        stage.advance(to: CACurrentMediaTime(), tilt: isUpright ? tilt : .zero)
        // Home shows through once the last bell's wave has passed over it.
        if view.isOpaque == stage.isLanding { view.isOpaque = !stage.isLanding }

        let size = view.drawableSize
        guard let pipelines, view.bounds.width > 0, let targets = targets(for: size),
              let buffer = queue.makeCommandBuffer() else { return }

        // A phone that is hot or saving power gets half the motes, each brighter,
        // at half the rate.
        let process = ProcessInfo.processInfo
        let eases = process.isLowPowerModeEnabled || process.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        view.preferredFramesPerSecond = eases ? 30 : 60
        let motes = eases ? Self.moteCount / 2 : Self.moteCount

        let looks = stage.looks(size: size, scale: size.width / view.bounds.width, brightness: eases ? 1.7 : 1)
        var (uniforms, leaving) = (looks.now.uniforms, looks.leaving.uniforms)
        let length = MemoryLayout<LightUniforms>.stride
        let segmentsLength = looks.now.segments.count * MemoryLayout<SIMD4<Float>>.stride

        pass(buffer, into: targets.scene) { encoder in
            encoder.setVertexBytes(&uniforms, length: length, index: 0)
            encoder.setFragmentBytes(&uniforms, length: length, index: 0)
            encoder.setFragmentBytes(&leaving, length: length, index: 1)
            encoder.setRenderPipelineState(pipelines.glow)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

            encoder.setRenderPipelineState(pipelines.stars)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: Self.starCount)

            encoder.setRenderPipelineState(pipelines.motes)
            encoder.setVertexBytes(looks.now.segments, length: segmentsLength, index: 1)
            encoder.setVertexBytes(&leaving, length: length, index: 4)
            encoder.setVertexBytes(looks.leaving.segments, length: segmentsLength, index: 5)
            encoder.setVertexBuffer(stage.fromGlyph.flatMap { glyphs[$0] } ?? blank, offset: 0, index: 2)
            encoder.setVertexBuffer(stage.toGlyph.flatMap { glyphs[$0] } ?? blank, offset: 0, index: 3)
            encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: motes)
        }

        let (near, far) = (targets.near, targets.far)
        for (source, target, step) in [
            (targets.scene, near[0], SIMD2<Float>(0.8, 0)), (near[0], near[1], SIMD2(0, 0.8)),
            (near[1], far[0], SIMD2(1.1, 0)), (far[0], far[1], SIMD2(0, 1.1)),
            (far[1], far[0], SIMD2(1.6, 0)), (far[0], far[1], SIMD2(0, 1.6)),
        ] {
            pass(buffer, into: target) { encoder in
                var step = step / SIMD2(Float(target.width), Float(target.height))
                encoder.setRenderPipelineState(pipelines.blur)
                encoder.setFragmentTexture(source, index: 0)
                encoder.setFragmentBytes(&step, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }

        // The drawable is asked for last, so it is held for as short as possible.
        guard let drawable = view.currentDrawable else { return }
        pass(buffer, into: drawable.texture) { encoder in
            encoder.setRenderPipelineState(pipelines.composite)
            encoder.setFragmentBytes(&uniforms, length: length, index: 0)
            encoder.setFragmentTextures([targets.scene, near[1], far[1]], range: 0..<3)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        buffer.present(drawable)
        buffer.commit()
    }

    private func pass(_ buffer: any MTLCommandBuffer, into texture: any MTLTexture,
                      _ draw: (any MTLRenderCommandEncoder) -> Void) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = texture
        // Every pass starts by covering the whole texture.
        descriptor.colorAttachments[0].loadAction = .dontCare
        descriptor.colorAttachments[0].storeAction = .store
        guard let encoder = buffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        draw(encoder)
        encoder.endEncoding()
    }

    private func targets(for size: CGSize) -> Targets? {
        if let targets, targets.size == size { return targets }
        guard size.width >= 12, size.height >= 12 else { return nil }
        func texture(_ divisor: CGFloat) -> (any MTLTexture)? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: Self.sceneFormat, width: Int(size.width / divisor),
                height: Int(size.height / divisor), mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            return device.makeTexture(descriptor: descriptor)
        }
        guard let scene = texture(1), let near1 = texture(4), let near2 = texture(4),
              let far1 = texture(12), let far2 = texture(12) else { return nil }
        targets = Targets(size: size, scene: scene, near: [near1, near2], far: [far1, far2])
        return targets
    }

    /// How far the phone leans from how it is usually held, -1 to 1.
    private var tilt: SIMD2<Double>? {
        guard let gravity = motion.deviceMotion?.gravity else { return nil }
        return SIMD2(min(max(gravity.x * 1.6, -1), 1), min(max((gravity.y + 0.75) * 1.6, -1), 1))
    }
}
