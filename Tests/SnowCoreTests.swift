import AppKit
import Metal
import QuartzCore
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
}
