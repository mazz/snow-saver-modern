import AppKit
import Metal
import QuartzCore
import simd
import XCTest
@testable import SnowCore

final class SnowCoreTests: XCTestCase {
    func testLegacyDefaults() {
        let defaults = UserDefaults(suiteName: "SnowCoreTests.\(UUID())")!
        SnowSettings.register(in: defaults)
        XCTAssertEqual(SnowSettings.load(from: defaults), .defaults)
        XCTAssertEqual(SnowSettings.defaults.flakes, 16)
        XCTAssertEqual(SnowSettings.defaults.depth, 8)
        XCTAssertEqual(SnowSettings.defaults.fog, 0.1)
        XCTAssertEqual(SnowSettings.defaults.size, 1)
        XCTAssertEqual(SnowSettings.defaults.sky, SIMD3<Float>(0.349, 0.514, 0.71))
        let changed = SnowSettings(flakes: 30, size: 2, depth: 12, fog: 0.2, sky: SIMD3(1, 0, 0.5))
        changed.save(to: defaults)
        XCTAssertEqual(SnowSettings.load(from: defaults), changed)
    }

    func testResetToDefaultsCanBeCancelledOrSaved() throws {
        _ = NSApplication.shared
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "SnowCoreTests.\(UUID())"))
        SnowSettings.register(in: defaults)
        let custom = SnowSettings(flakes: 30, size: 2, depth: 12, fog: 0.2, sky: SIMD3(1, 0, 0.5))
        custom.save(to: defaults)
        var changes: [SnowSettings] = []
        let preferences = SnowPreferences(defaults: defaults) { changes.append($0) }
        let panel = preferences.show()
        let content = try XCTUnwrap(panel.contentView)
        let reset = try XCTUnwrap(button("Reset to Defaults", in: content))
        let cancel = try XCTUnwrap(button("Cancel", in: content))
        let sliders = descendants(in: content).compactMap { $0 as? NSSlider }
        let color = try XCTUnwrap(descendants(in: content).compactMap { $0 as? NSColorWell }.first)
        XCTAssertEqual(sliders.prefix(3).map(\.doubleValue), [30, 2, 12])
        XCTAssertEqual(sliders[3].doubleValue, 0.2, accuracy: 0.0001)
        reset.performClick(nil)
        XCTAssertEqual(sliders.prefix(3).map(\.doubleValue), [16, 1, 8])
        XCTAssertEqual(sliders[3].doubleValue, 0.1, accuracy: 0.0001)
        let rgb = try XCTUnwrap(color.color.usingColorSpace(.deviceRGB))
        XCTAssertEqual(rgb.redComponent, 0.349, accuracy: 0.0001)
        XCTAssertEqual(rgb.greenComponent, 0.514, accuracy: 0.0001)
        XCTAssertEqual(rgb.blueComponent, 0.71, accuracy: 0.0001)
        XCTAssertEqual(SnowSettings.load(from: defaults), custom)
        XCTAssertTrue(changes.isEmpty)
        cancel.performClick(nil)
        XCTAssertEqual(SnowSettings.load(from: defaults), custom)
        XCTAssertTrue(changes.isEmpty)
        let reopened = preferences.show()
        let reopenedContent = try XCTUnwrap(reopened.contentView)
        try XCTUnwrap(button("Reset to Defaults", in: reopenedContent)).performClick(nil)
        try XCTUnwrap(button("OK", in: reopenedContent)).performClick(nil)
        XCTAssertEqual(SnowSettings.load(from: defaults), .defaults)
        XCTAssertEqual(changes, [.defaults])
    }

    private func descendants(in view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(in: $0) }
    }

    private func button(_ title: String, in view: NSView) -> NSButton? {
        descendants(in: view).compactMap { $0 as? NSButton }.first { $0.title == title }
    }

    func testDepthOrderAndOriginalSpawn() {
        let simulation = SnowSimulation(settings: .defaults, random: { 0.5 })
        XCTAssertEqual(simulation.flakes.count, 16)
        XCTAssertEqual(simulation.flakes.first?.position.z, -14)
        XCTAssertEqual(simulation.flakes.last?.position.z, -6.5)
        XCTAssertEqual(simulation.flakes.first?.position.x, 0)
        XCTAssertEqual(simulation.flakes.first?.position.y, 13)
        XCTAssertEqual(simulation.flakes.first?.textureIndex, 3)
        XCTAssertEqual(simulation.flakes.first?.rotation.x ?? 0, .pi, accuracy: 0.0001)
    }

    func testSpawnMarginsAcrossAspectRatiosAndWraps() {
        var sample: Float = 0
        let simulation = SnowSimulation(settings: SnowSettings(flakes: 1, depth: 1), random: { sample })
        for aspect in [Float(16.0 / 9), Float(4.0 / 3), Float(9.0 / 16)] {
            simulation.setAspectRatio(aspect)
            let projection = SnowFrameUniforms.perspective(aspect: aspect)
            sample = 0
            simulation.configure(SnowSettings(flakes: 2, depth: 1))
            simulation.configure(SnowSettings(flakes: 1, depth: 1))
            let first = simulation.flakes[0].position
            let left = projection * SIMD4(first.x, 0, first.z, 1)
            XCTAssertEqual((left.x / left.w + 1) / 2, 0.05, accuracy: 0.0001)
            sample = 1
            for _ in 0..<60 { simulation.advance(by: 0.1) }
            let wrapped = simulation.flakes[0].position
            let right = projection * SIMD4(wrapped.x, 0, wrapped.z, 1)
            XCTAssertEqual((right.x / right.w + 1) / 2, 0.95, accuracy: 0.0001)
        }
    }

    func testResizingPreservesNormalizedHorizontalPosition() {
        let simulation = SnowSimulation(settings: SnowSettings(flakes: 1), random: { 0.25 })
        let initial = simulation.flakes[0].position
        let oldProjection = SnowFrameUniforms.perspective(aspect: simulation.aspectRatio)
        let old = oldProjection * SIMD4(initial.x, 0, initial.z, 1)
        simulation.setAspectRatio(9.0 / 16)
        let resized = simulation.flakes[0].position
        let newProjection = SnowFrameUniforms.perspective(aspect: simulation.aspectRatio)
        let new = newProjection * SIMD4(resized.x, 0, resized.z, 1)
        XCTAssertEqual(new.x / new.w, old.x / old.w, accuracy: 0.0001)
        XCTAssertEqual(resized.y, initial.y)
        XCTAssertEqual(resized.z, initial.z)
    }

    func testFixedPhysicsAndWrapping() {
        let simulation = SnowSimulation(settings: SnowSettings(flakes: 1, depth: 1), random: { 0.5 })
        let first = simulation.flakes[0]
        simulation.advance(by: SnowSimulation.frameInterval * 0.5)
        XCTAssertEqual(simulation.flakes[0].position.y, first.position.y)
        simulation.advance(by: SnowSimulation.frameInterval * 0.5)
        XCTAssertEqual(simulation.flakes[0].position.y, first.position.y - 0.1, accuracy: 0.00001)
        XCTAssertEqual(simulation.flakes[0].rotation.x - first.rotation.x, 2 * .pi / 180, accuracy: 0.00001)
        simulation.advance(by: 0.1)
        simulation.advance(by: 0.1)
        simulation.advance(by: 0.1)
        for _ in 0..<100 { simulation.advance(by: 0.1) }
        XCTAssertGreaterThanOrEqual(simulation.flakes[0].position.y, -7)
        XCTAssertLessThanOrEqual(simulation.flakes[0].position.y, 3.5)
    }

    func testFogAndConfiguration() {
        let simulation = SnowSimulation()
        XCTAssertEqual(simulation.fogEnd, 16)
        simulation.configure(SnowSettings(fog: 0))
        XCTAssertEqual(simulation.fogEnd, 8)
        simulation.configure(SnowSettings(fog: 0.2))
        XCTAssertEqual(simulation.fogEnd, 12)
        simulation.configure(SnowSettings(flakes: 42, size: 2))
        XCTAssertEqual(simulation.flakes.count, 42)
        XCTAssertTrue(simulation.flakes.allSatisfy { $0.size == 2 })
        simulation.configure(SnowSettings(flakes: 0, depth: -1))
        XCTAssertEqual(simulation.flakes.count, 1)
        XCTAssertEqual(simulation.settings.depth, 1)
    }

    func testMetalShaderAndSixOriginalTextures() throws {
        guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip("Metal is unavailable") }
        let renderer = try SnowRenderer(simulation: SnowSimulation())
        XCTAssertNotNil(renderer.layer.device)
        XCTAssertEqual(renderer.layer.pixelFormat, .bgra8Unorm)
        let bundle = Bundle(for: SnowRenderer.self)
        for index in 1...6 { XCTAssertNotNil(bundle.url(forResource: "snowflake\(index)", withExtension: "png")) }
        XCTAssertNotNil(bundle.url(forResource: "default", withExtension: "metallib"))
        XCTAssertEqual(MemoryLayout<SnowflakeInstance>.stride, 64)
        XCTAssertEqual(MemoryLayout<SnowFrameUniforms>.stride, 96)
        renderer.resize(CGRect(x: 0, y: 0, width: 64, height: 64), scale: 1)
        let command = try XCTUnwrap(renderer.renderFrame())
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        XCTAssertNil(command.error)
    }

    func testSnowflakeTriangleStripCoversAllFourCorners() throws {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { throw XCTSkip("Metal is unavailable") }
        let bundle = Bundle(for: SnowRenderer.self)
        let library = try device.makeDefaultLibrary(bundle: bundle)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "snowVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "snowFragment")
        descriptor.colorAttachments[0].pixelFormat = .rgba8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        let targetDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 64,
                                                                        height: 64, mipmapped: false)
        targetDescriptor.usage = [.renderTarget, .shaderRead]
        targetDescriptor.storageMode = .shared
        let target = try XCTUnwrap(device.makeTexture(descriptor: targetDescriptor))
        let sourceDescriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 2,
                                                                        height: 2, mipmapped: false)
        sourceDescriptor.textureType = .type2DArray
        sourceDescriptor.arrayLength = 6
        sourceDescriptor.usage = .shaderRead
        let source = try XCTUnwrap(device.makeTexture(descriptor: sourceDescriptor))
        let white: [UInt8] = [255, 255, 255, 255, 255, 255, 255, 255,
                              255, 255, 255, 255, 255, 255, 255, 255]
        for index in 0..<6 {
            source.replace(region: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0, slice: index,
                           withBytes: white, bytesPerRow: 8, bytesPerImage: 16)
        }
        let samplerDescriptor = MTLSamplerDescriptor()
        samplerDescriptor.minFilter = .nearest
        samplerDescriptor.magFilter = .nearest
        let sampler = try XCTUnwrap(device.makeSamplerState(descriptor: samplerDescriptor))
        let instance = SnowflakeInstance(position: SIMD3(0, 0, -2), size: 0.2,
                                         rotation: SIMD3(.pi / 2, 0, 0), textureIndex: 0)
        let instanceBuffer = try XCTUnwrap(device.makeBuffer(bytes: [instance],
                                                             length: MemoryLayout<SnowflakeInstance>.stride,
                                                             options: .storageModeShared))
        var uniforms = SnowFrameUniforms(projection: SnowFrameUniforms.perspective(aspect: 1),
                                         sky: .zero, fogStart: 8, fogEnd: 16, fogEnabled: 0)
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        let command = try XCTUnwrap(queue.makeCommandBuffer())
        let encoder = try XCTUnwrap(command.makeRenderCommandEncoder(descriptor: pass))
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(instanceBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<SnowFrameUniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<SnowFrameUniforms>.stride, index: 1)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentSamplerState(sampler, index: 0)
        encoder.drawPrimitives(type: SnowRenderer.primitiveType, vertexStart: 0, vertexCount: SnowRenderer.vertexCount)
        encoder.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        XCTAssertEqual(command.status, .completed)
        var pixels = [UInt8](repeating: 0, count: 64 * 64 * 4)
        target.getBytes(&pixels, bytesPerRow: 64 * 4, from: MTLRegionMake2D(0, 0, 64, 64), mipmapLevel: 0)
        for (x, y) in [(25, 23), (38, 23), (25, 40), (38, 40), (32, 32)] {
            let offset = (y * 64 + x) * 4
            XCTAssertEqual(Array(pixels[offset..<(offset + 3)]), [255, 255, 255], "Missing quad coverage at \(x), \(y)")
        }
        let outside = (5 * 64 + 5) * 4
        XCTAssertEqual(Array(pixels[outside..<(outside + 3)]), [0, 0, 0])
    }
}
