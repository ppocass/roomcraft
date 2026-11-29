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
        try buildImpl(document, options: options)
    }
}

extension SceneBuilder {
    private static func buildImpl(_ document: Sh3dDocument, options: SceneBuildOptions) throws -> [ScenePart] {
        let snapshot = try document.snapshot
        let levelsById = Dictionary(uniqueKeysWithValues: snapshot.levels.map { ($0.id, $0) })
        let defaultWallHeight = snapshot.wallHeight ?? 250.0

        var parts: [ScenePart] = []

        parts.append(contentsOf: WallSceneBuilder.buildWalls(
            walls: snapshot.walls,
            pieces: snapshot.pieces,
            levelsById: levelsById,
            defaultWallHeight: defaultWallHeight,
            options: options
        ))

        parts.append(contentsOf: buildRooms(
            rooms: snapshot.rooms,
            levelsById: levelsById,
            defaultWallHeight: defaultWallHeight,
            options: options
        ))

        parts.append(contentsOf: WallSceneBuilder.buildBaseboards(
            walls: snapshot.walls,
            pieces: snapshot.pieces,
            levelsById: levelsById,
            options: options
        ))

        parts.append(contentsOf: FurnitureSceneBuilder.buildFurniture(
            document: document,
            pieces: snapshot.pieces,
            levelsById: levelsById,
            options: options
        ))

        return parts
    }

    private static func buildRooms(
        rooms: [HomeRoom],
        levelsById: [String: HomeLevel],
        defaultWallHeight: Double,
        options: SceneBuildOptions
    ) -> [ScenePart] {
        var parts: [ScenePart] = []
        for room in rooms {
            if let filterLevel = options.levelId, room.level != filterLevel {
                continue
            }
            guard room.points.count >= 3 else { continue }

            let level = room.level.flatMap { levelsById[$0] }
            let floorY = level?.elevation ?? 0.0
            let ceilingY = floorY + (level?.height ?? defaultWallHeight)

            if room.floorVisible || options.includeInvisible {
                let floorMesh = MeshBuilder.floor(points: room.points, elevation: floorY, facingUp: true)
                if floorMesh.triangleCount > 0 {
                    let color = (room.floorColor.map { $0 & 0xFFFFFF }) ?? 0xD0D0D0
                    parts.append(ScenePart(
                        elementId: room.id,
                        kind: .floor,
                        level: room.level,
                        material: SceneMaterial(name: WallSceneBuilder.materialName("floor", color), color: color),
                        mesh: floorMesh,
                        uvs: []
                    ))
                }
            }

            if room.ceilingVisible || options.includeInvisible {
                let ceilingMesh = MeshBuilder.floor(points: room.points, elevation: ceilingY, facingUp: false)
                if ceilingMesh.triangleCount > 0 {
                    let color = (room.ceilingColor.map { $0 & 0xFFFFFF }) ?? 0xFFFFFF
                    parts.append(ScenePart(
                        elementId: room.id,
                        kind: .ceiling,
                        level: room.level,
                        material: SceneMaterial(name: WallSceneBuilder.materialName("ceiling", color), color: color),
                        mesh: ceilingMesh,
                        uvs: []
                    ))
                }
            }
        }
        return parts
    }
}

public enum SceneExport {
    /// One OBJ group per part named "<kind>_<elementId>_<n>", one MTL material per distinct SceneMaterial.
    public static func obj(_ parts: [ScenePart], mtlFileName: String) -> (obj: String, mtl: String) {
        objImpl(parts, mtlFileName: mtlFileName)
    }
}
