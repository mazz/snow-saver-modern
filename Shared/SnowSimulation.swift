import Foundation
import simd

public struct SnowSettings: Equatable, Sendable {
    public static let defaults = SnowSettings()

    public var flakes: Int
    public var size: Float
    public var depth: Float
    public var fog: Float
    public var sky: SIMD3<Float>

    public init(flakes: Int = 16, size: Float = 1, depth: Float = 8, fog: Float = 0.1,
                sky: SIMD3<Float> = SIMD3(0.349, 0.514, 0.71)) {
        self.flakes = flakes
        self.size = size
        self.depth = depth
        self.fog = fog
        self.sky = sky
    }

    public var sanitized: SnowSettings {
        SnowSettings(flakes: min(1000, max(1, flakes)),
                     size: size.isFinite ? min(5, max(0.05, size)) : 1,
                     depth: depth.isFinite ? min(80, max(1, depth)) : 8,
                     fog: fog.isFinite ? min(1, max(0, fog)) : 0.1,
                     sky: SIMD3(clampColor(sky.x), clampColor(sky.y), clampColor(sky.z)))
    }

    private func clampColor(_ value: Float) -> Float {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    public static func load(from defaults: UserDefaults) -> SnowSettings {
        SnowSettings(flakes: Int(defaults.float(forKey: "Snowflakes")),
                     size: defaults.float(forKey: "FlakeSize"),
                     depth: defaults.float(forKey: "Depth"),
                     fog: defaults.float(forKey: "Fog"),
                     sky: SIMD3(defaults.float(forKey: "SkyRed"),
                                defaults.float(forKey: "SkyGreen"),
                                defaults.float(forKey: "SkyBlue"))).sanitized
    }

    public static func register(in defaults: UserDefaults) {
        defaults.register(defaults: [
            "Snowflakes": 16.0, "FlakeSize": 1.0, "Depth": 8.0, "Fog": 0.1,
            "SkyRed": 0.349, "SkyGreen": 0.514, "SkyBlue": 0.71
        ])
    }

    public func save(to defaults: UserDefaults) {
        let settings = sanitized
        defaults.set(Float(settings.flakes), forKey: "Snowflakes")
        defaults.set(settings.size, forKey: "FlakeSize")
        defaults.set(settings.depth, forKey: "Depth")
        defaults.set(settings.fog, forKey: "Fog")
        defaults.set(settings.sky.x, forKey: "SkyRed")
        defaults.set(settings.sky.y, forKey: "SkyGreen")
        defaults.set(settings.sky.z, forKey: "SkyBlue")
    }
}

public struct SnowflakeInstance {
    public var position: SIMD3<Float>
    public var size: Float
    public var rotation: SIMD3<Float>
    public var textureIndex: UInt32
}

struct SnowflakeState {
    var instance: SnowflakeInstance
    var spin: SIMD3<Float>
}

public final class SnowSimulation {
    public static let frameInterval: Double = 1.0 / 30
    public static let textureCount = 6
    public static let minimumDepth: Float = 6
    public static let fogStart: Float = 8
    public static let horizontalMargin: Float = 0.05

    public private(set) var settings: SnowSettings
    public private(set) var flakes: [SnowflakeInstance] = []
    public private(set) var aspectRatio: Float = 16.0 / 9.0
    private var states: [SnowflakeState] = []
    private var random: () -> Float
    private var elapsed: Double = 0

    public init(settings: SnowSettings = .defaults, random: @escaping () -> Float = { Float.random(in: 0...1) }) {
        self.settings = settings.sanitized
        self.random = random
        rebuild()
    }

    public func configure(_ settings: SnowSettings) {
        let next = settings.sanitized
        if next.flakes != self.settings.flakes || next.depth != self.settings.depth {
            self.settings = next
            rebuild()
        } else {
            self.settings = next
            for i in states.indices {
                states[i].instance.size = next.size
            }
            refreshInstances()
        }
    }

    public func setAspectRatio(_ aspect: Float) {
        guard aspect.isFinite, aspect > 0 else { return }
        let next = max(0.001, aspect)
        guard next != aspectRatio else { return }
        let scale = next / aspectRatio
        for i in states.indices {
            states[i].instance.position.x *= scale
        }
        aspectRatio = next
        refreshInstances()
    }

    public func advance(by delta: Double) {
        guard delta > 0, delta.isFinite else { return }
        elapsed += min(delta, 0.1)
        let step = Self.frameInterval
        while elapsed + 1e-9 >= step {
            for i in states.indices {
                var flake = states[i]
                flake.instance.position.y -= 0.1
                flake.instance.rotation += flake.spin
                if flake.instance.position.y < flake.instance.position.z {
                    flake.instance.position.y = -flake.instance.position.z * 0.5
                    let halfWidth = horizontalSpawnExtent(depth: abs(flake.instance.position.z))
                    flake.instance.position.x = (random() * 2 - 1) * halfWidth
                    flake.instance.textureIndex = textureIndex()
                }
                states[i] = flake
            }
            elapsed -= step
        }
        refreshInstances()
    }

    public func renderImmediately() {
        refreshInstances()
    }

    public var fogEnd: Float {
        guard settings.fog > 0 else { return Self.fogStart }
        return Self.fogStart + settings.depth * min(1, 0.1 / settings.fog)
    }

    private func rebuild() {
        states = (0..<settings.flakes).map { index in
            let depth = Self.minimumDepth + settings.depth * Float(settings.flakes - index) / Float(settings.flakes)
            let z = -depth
            let x = (random() * 2 - 1) * horizontalSpawnExtent(depth: depth)
            let y = depth - random() * 2
            let rotation = SIMD3(random(), random(), random()) * (360 * .pi / 180)
            let spin = SIMD3(random(), random(), random()) * (4 * .pi / 180)
            return SnowflakeState(instance: SnowflakeInstance(position: SIMD3(x, y, z), size: settings.size,
                                                               rotation: rotation, textureIndex: textureIndex()),
                                  spin: spin)
        }
        refreshInstances()
    }

    private func horizontalSpawnExtent(depth: Float) -> Float {
        depth * tan(SnowFrameUniforms.fieldOfViewDegrees * Float.pi / 360) * aspectRatio *
            (1 - 2 * Self.horizontalMargin)
    }

    private func textureIndex() -> UInt32 {
        UInt32(min(Self.textureCount - 1, Int(random() * Float(Self.textureCount))))
    }

    private func refreshInstances() {
        flakes = states.map(\.instance)
    }
}

public struct SnowFrameUniforms {
    static let fieldOfViewDegrees: Float = 45
    public var projection: simd_float4x4
    public var sky: SIMD4<Float>
    public var fogStart: Float
    public var fogEnd: Float
    public var fogEnabled: Float
    public var padding: Float = 0

    public static func perspective(aspect: Float, near: Float = 0.1, far: Float = 100) -> simd_float4x4 {
        let y = 1 / tan(fieldOfViewDegrees * Float.pi / 360)
        let x = y / max(0.001, aspect)
        return simd_float4x4(columns: (SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0),
                                       SIMD4(0, 0, -(far + near) / (far - near), -1),
                                       SIMD4(0, 0, -2 * far * near / (far - near), 0)))
    }
}
