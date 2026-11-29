import Foundation

/// 3D point in meters using Y-up right-handed coordinates (X right, Y up, Z forward/down in plan).
public struct Vec3: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// 2D point in meters (plan X, Z).
public struct Vec2: Codable, Equatable, Sendable {
    public var x: Double
    public var z: Double

    public init(x: Double, z: Double) {
        self.x = x
        self.z = z
    }
}

/// Wall baseboard / plinth configuration.
public struct BaseboardSpec: Codable, Equatable, Sendable {
    public var heightMeters: Double
    public var thicknessMeters: Double
    public var colorHex: String

    public init(heightMeters: Double = 0.08, thicknessMeters: Double = 0.015, colorHex: String = "#f5f5f4") {
        self.heightMeters = heightMeters
        self.thicknessMeters = thicknessMeters
        self.colorHex = colorHex
    }
}

/// Straight wall segment between two 2D endpoints.
public struct Wall: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var start: Vec2
    public var end: Vec2
    public var heightMeters: Double
    public var thicknessMeters: Double
    public var frontBaseboard: BaseboardSpec?
    public var backBaseboard: BaseboardSpec?

    public init(
        id: String = UUID().uuidString,
        start: Vec2,
        end: Vec2,
        heightMeters: Double = 2.5,
        thicknessMeters: Double = 0.075,
        frontBaseboard: BaseboardSpec? = nil,
        backBaseboard: BaseboardSpec? = nil
    ) {
        self.id = id
        self.start = start
        self.end = end
        self.heightMeters = heightMeters
        self.thicknessMeters = thicknessMeters
        self.frontBaseboard = frontBaseboard
        self.backBaseboard = backBaseboard
    }

    public var lengthMeters: Double {
        hypot(end.x - start.x, end.z - start.z)
    }
}

/// Root scene container designed for lossless .sh3d round-trip plus Roomcraft extensions.
public struct SceneDocument: Codable, Equatable, Sendable {
    public var name: String
    public var walls: [Wall]

    public init(name: String = "Untitled", walls: [Wall] = []) {
        self.name = name
        self.walls = walls
    }
}
