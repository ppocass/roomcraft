import Foundation

// 3D scene assembled from a Sh3dDocument. Centimeters, Y up, (planX, elevation, planY), like SH3D.
// Consumed by the macOS renderer (SceneKit/Metal) and by OBJ export.

public enum ScenePartKind: String, Codable, Equatable, Sendable {
    case wallLeft, wallRight, wallTop, wallEnds   // wall faces split by side so each side gets its own material
    case floor, ceiling
    case baseboard
    case furniture
}

public struct SceneMaterial: Equatable, Sendable {
    public var name: String
    public var color: UInt32            // 0xRRGGBB (alpha ignored)
    public var textureEntry: String?    // archive entry path of the image, if any
    public var opacity: Double          // 1 = opaque
    public init(name: String, color: UInt32, textureEntry: String? = nil, opacity: Double = 1) {
        self.name = name; self.color = color; self.textureEntry = textureEntry; self.opacity = opacity
    }
}

public struct ScenePart: Equatable, Sendable {
    public var elementId: String        // id attribute of the source element in Home.xml
    public var kind: ScenePartKind
    public var level: String?
    public var material: SceneMaterial
    public var mesh: TriMesh            // world coordinates
    public var uvs: [UV]                // empty, or one per mesh position
}

public struct SceneBuildOptions: Sendable {
    public var includeFurniture: Bool = true
    public var includeInvisible: Bool = false
    public var levelId: String? = nil   // nil = all levels
    public init() {}
}

public enum SceneBuilder {
    /// Walls: WallGeometry outline extruded from level elevation to wall height (heightAtEnd => sloped top),
    /// with rectangular openings cut for every doorOrWindow whose footprint crosses the wall
    /// (straight walls; arc walls are kept whole for now). Default wall color 0xFFFFFF.
    /// Rooms: floor at level elevation (if floorVisible), ceiling at elevation + level height (if ceilingVisible).
    /// Baseboards: MeshBuilder.baseboardOutline extruded to baseboard height, interrupted at door openings.
    /// Furniture: OBJ model from the archive (model attribute; MTL via mtllib, resolved relative to the model entry),
    /// modelRotation (3x3 row-major) applied, then scaled to width/depth/height, mirrored if modelMirrored,
    /// rotated by angle around Y, translated so the footprint center is (x, y) and the bottom is at
    /// level elevation + elevation. One part per OBJ group/material. A model that fails to load becomes a box.
    public static func build(_ document: Sh3dDocument, options: SceneBuildOptions = SceneBuildOptions()) throws -> [ScenePart] {
        fatalError("TODO: SceneBuilder.build")
    }
}

public enum SceneExport {
    /// One OBJ group per part named "<kind>_<elementId>_<n>", one MTL material per distinct SceneMaterial.
    public static func obj(_ parts: [ScenePart], mtlFileName: String) -> (obj: String, mtl: String) {
        fatalError("TODO: SceneExport.obj")
    }
}
