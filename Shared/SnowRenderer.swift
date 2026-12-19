import AppKit
import CoreGraphics
import ImageIO
import Metal
import QuartzCore
import simd
import UniformTypeIdentifiers

public enum SnowRendererError: Error, CustomStringConvertible {
    case metalUnavailable
    case pipeline(String)
    case texture(String)
    case resources(String)

    public var description: String {
        switch self {
        case .metalUnavailable: return "A Metal-capable GPU is required."
        case .pipeline(let reason): return "Could not initialize Metal: \(reason)"
        case .texture(let reason): return "Could not load snowflake textures: \(reason)"
        case .resources(let reason): return "Could not load SnowCore resources: \(reason)"
        }
    }
}

private final class SnowBufferPool: @unchecked Sendable {
    private let lock = NSLock()
    private var available: [Int] = []

    func reset(count: Int) {
        lock.lock()
        available = Array(0..<count)
        lock.unlock()
    }

    func take() -> Int? {
        lock.lock()
        defer { lock.unlock() }
        return available.popLast()
    }

    func release(_ index: Int) {
        lock.lock()
        available.append(index)
        lock.unlock()
    }
}

private enum SnowBufferResult {
    case available(Int, MTLBuffer)
    case busy
    case failure
}

public final class SnowRenderer {
    static let primitiveType = MTLPrimitiveType.triangleStrip
    static let vertexCount = 4
    public let layer = CAMetalLayer()
    public let simulation: SnowSimulation
    public var onError: ((Error) -> Void)?

    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let textures: MTLTexture
    private let sampler: MTLSamplerState
    private var buffers: [MTLBuffer] = []
    private let bufferCount = 3
    private var bufferCapacity = 0
    private let bufferPool = SnowBufferPool()
    private let device: MTLDevice
    private var lastFrame: CFTimeInterval?
    private var reportedFailure = false
    private var allocated = false

    public init(simulation: SnowSimulation) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw SnowRendererError.metalUnavailable
        }
        self.device = device
        self.queue = queue
        self.simulation = simulation
        let bundle = Bundle(for: SnowRenderer.self)
        let library: MTLLibrary
        do {
            library = try device.makeDefaultLibrary(bundle: bundle)
        } catch {
            throw SnowRendererError.resources(error.localizedDescription)
        }
        guard let vertex = library.makeFunction(name: "snowVertex"),
              let fragment = library.makeFunction(name: "snowFragment") else {
            throw SnowRendererError.resources("snowVertex or snowFragment is missing from default.metallib")
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertex
        descriptor.fragmentFunction = fragment
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        descriptor.colorAttachments[0].isBlendingEnabled = true
        descriptor.colorAttachments[0].rgbBlendOperation = .add
        descriptor.colorAttachments[0].alphaBlendOperation = .add
        descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationRGBBlendFactor = .one
        descriptor.colorAttachments[0].sourceAlphaBlendFactor = .sourceAlpha
        descriptor.colorAttachments[0].destinationAlphaBlendFactor = .one
        do {
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw SnowRendererError.pipeline(error.localizedDescription)
        }
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .linear
        samplerDescriptor.magFilter = .linear
        samplerDescriptor.mipFilter = .linear
        guard let sampler = device.makeSamplerState(descriptor: samplerDescriptor) else {
            throw SnowRendererError.pipeline("Could not allocate a texture sampler")
        }
        self.sampler = sampler
        textures = try Self.loadTextures(device: device, bundle: bundle)
        layer.device = device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.isOpaque = true
        layer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.allowsNextDrawableTimeout = false
    }

    public func resize(_ bounds: CGRect, scale: CGFloat) {
        guard bounds.width > 0, bounds.height > 0, scale > 0 else { return }
        let width = max(1, Int((bounds.width * scale).rounded()))
        let height = max(1, Int((bounds.height * scale).rounded()))
        layer.contentsScale = scale
        if layer.drawableSize.width != CGFloat(width) || layer.drawableSize.height != CGFloat(height) {
            layer.drawableSize = CGSize(width: width, height: height)
        }
        simulation.setAspectRatio(Float(width) / Float(height))
    }

    public func resetClock() {
        lastFrame = nil
    }

    public func draw() {
        _ = renderFrame()
    }

    @discardableResult
    func renderFrame() -> MTLCommandBuffer? {
        let now = CACurrentMediaTime()
        if let lastFrame {
            simulation.advance(by: now - lastFrame)
        } else {
            simulation.renderImmediately()
        }
        lastFrame = now
        guard layer.drawableSize.width > 0, layer.drawableSize.height > 0 else { return nil }
        guard let drawable = layer.nextDrawable() else { return nil }
        guard let command = queue.makeCommandBuffer() else {
            report(SnowRendererError.pipeline("Could not allocate a command buffer"))
            return nil
        }
        let (index, buffer): (Int, MTLBuffer)
        switch instanceBuffer() {
        case .available(let availableIndex, let availableBuffer):
            (index, buffer) = (availableIndex, availableBuffer)
        case .busy:
            return nil
        case .failure:
            report(SnowRendererError.pipeline("Could not allocate an instance buffer"))
            return nil
        }
        let flakes = simulation.flakes
        let pointer = buffer.contents().bindMemory(to: SnowflakeInstance.self, capacity: flakes.count)
        for (index, flake) in flakes.enumerated() { pointer[index] = flake }
        let aspect = Float(layer.drawableSize.width / layer.drawableSize.height)
        let sky = simulation.settings.sky
        var uniforms = SnowFrameUniforms(projection: SnowFrameUniforms.perspective(aspect: aspect),
                                         sky: SIMD4(sky, 1), fogStart: SnowSimulation.fogStart,
                                         fogEnd: simulation.fogEnd,
                                         fogEnabled: simulation.settings.fog > 0 ? 1 : 0)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: Double(sky.x), green: Double(sky.y),
                                                            blue: Double(sky.z), alpha: 1)
        guard let encoder = command.makeRenderCommandEncoder(descriptor: pass) else {
            bufferPool.release(index)
            report(SnowRendererError.pipeline("Could not allocate a render encoder"))
            return nil
        }
        encoder.label = "Snow"
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<SnowFrameUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SnowFrameUniforms>.stride, index: 1)
        encoder.setFragmentTexture(textures, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: Self.primitiveType, vertexStart: 0, vertexCount: Self.vertexCount,
                               instanceCount: flakes.count)
        encoder.endEncoding()
        command.present(drawable)
        let pool = bufferPool
        command.addCompletedHandler { _ in pool.release(index) }
        command.commit()
        return command
    }

    private func instanceBuffer() -> SnowBufferResult {
        let count = simulation.flakes.count
        if !allocated || count > bufferCapacity {
            let capacity = max(64, count)
            let length = capacity * MemoryLayout<SnowflakeInstance>.stride
            var replacements: [MTLBuffer] = []
            for _ in 0..<bufferCount {
                guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else { return .failure }
                replacements.append(buffer)
            }
            if !allocated { bufferPool.reset(count: bufferCount) }
            buffers = replacements
            bufferCapacity = capacity
            allocated = true
        }
        guard let index = bufferPool.take() else { return .busy }
        return .available(index, buffers[index])
    }

    private func report(_ error: Error) {
        guard !reportedFailure else { return }
        reportedFailure = true
        onError?(error)
    }

    private static func loadTextures(device: MTLDevice, bundle: Bundle) throws -> MTLTexture {
        let names = (1...SnowSimulation.textureCount).map { "snowflake\($0)" }
        let images = try names.map { name -> CGImage in
            guard let url = bundle.url(forResource: name, withExtension: "png") else {
                throw SnowRendererError.texture("Missing \(name).png")
            }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                throw SnowRendererError.texture("Could not decode \(name).png")
            }
            return image
        }
        let width = 256
        let height = 256
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm,
                                                                  width: width, height: height, mipmapped: true)
        descriptor.textureType = .type2DArray
        descriptor.arrayLength = images.count
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw SnowRendererError.texture("Could not allocate the texture array")
        }
        let bytesPerRow = width * 4
        let bytes = bytesPerRow * height
        for (index, image) in images.enumerated() {
            var pixels = [UInt8](repeating: 0, count: bytes)
            let created = pixels.withUnsafeMutableBytes { data -> Bool in
                guard let context = CGContext(data: data.baseAddress, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: bytesPerRow,
                                              space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard created else { throw SnowRendererError.texture("Could not convert \(names[index]).png") }
            pixels.withUnsafeBytes { data in
                if let pointer = data.baseAddress {
                    texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, slice: index,
                                    withBytes: pointer, bytesPerRow: bytesPerRow, bytesPerImage: bytes)
                }
            }
        }
        guard let command = device.makeCommandQueue()?.makeCommandBuffer(),
              let encoder = command.makeBlitCommandEncoder() else {
            throw SnowRendererError.texture("Could not allocate a mipmap encoder")
        }
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        guard command.status == .completed else {
            throw SnowRendererError.texture(command.error?.localizedDescription ?? "Mipmap generation failed")
        }
        return texture
    }
}
