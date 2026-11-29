import Foundation

// Parametric furniture ("SketchUp side"). Centimeters. Local frame: origin at the bottom-left-back corner of the
// piece's bounding box, x = width (left -> right), y = height (up), z = depth (back -> front).

public struct PartMaterial: Codable, Equatable, Sendable {
    public var color: String            // "#RRGGBB"
    public var roughness: Double        // 0...1, PBR, kept in app-meta only
    public var metalness: Double        // 0...1, PBR, kept in app-meta only
    public var texture: String?         // reserved, not used in V1
    public init(color: String, roughness: Double = 0.6, metalness: Double = 0, texture: String? = nil) {
        self.color = color; self.roughness = roughness; self.metalness = metalness; self.texture = texture
    }
}

public enum PartShape: Codable, Equatable, Sendable {
    case box(width: Double, height: Double, depth: Double)
    case cylinder(radius: Double, height: Double, segments: Int)   // axis along local y
}

public struct FurniturePart: Codable, Equatable, Sendable {
    public var id: String               // stable within the recipe ("left-side", "shelf-2", "door-1")
    public var name: String             // shown in the UI ("Côté gauche")
    public var role: String             // "body", "facade", "handle", "top", "shelf", "leg", "back", "door"
    public var shape: PartShape
    public var position: Vec3           // min corner of the part (box) or base center (cylinder), local frame
    public var rotationY: Double        // degrees, around the part's own center, V1: multiples of 90 recommended
    public var material: PartMaterial
    public init(id: String, name: String, role: String, shape: PartShape, position: Vec3, rotationY: Double = 0,
                material: PartMaterial) {
        self.id = id; self.name = name; self.role = role; self.shape = shape; self.position = position
        self.rotationY = rotationY; self.material = material
    }
}

public struct FurnitureRecipe: Codable, Equatable, Sendable {
    public var formatVersion: Int       // 1
    public var name: String
    public var parts: [FurniturePart]
    public init(name: String, parts: [FurniturePart], formatVersion: Int = 1) {
        self.formatVersion = formatVersion; self.name = name; self.parts = parts
    }

    /// Bounding box of all parts (local frame). Throws FurnitureError.empty if there are no parts.
    public func bounds() throws -> (min: Vec3, max: Vec3) {
        try computeBounds()
    }

    /// OBJ (one group per part named by part id, one material per part "m_<part id>") + MTL with Kd from color,
    /// translated so bounds.min is the origin. Faces CCW from outside, normals per face.
    public func bake(mtlFileName: String) throws -> (obj: String, mtl: String) {
        try bakeModel(mtlFileName: mtlFileName)
    }
}

public enum FurnitureError: Error, Equatable {
    case empty
    case badDimension(partId: String)     // any size <= 0, segments < 3
    case badColor(partId: String)
    case duplicatePartId(String)
    case notARoomcraftPiece(String)       // pieceId has no recipe in app-meta
}

public enum FurnitureTemplates {
    /// Cabinet: 2 sides, bottom, top, back (thickness 0.8), `shelves` evenly spaced shelves,
    /// `doors` front doors splitting the width (0 = open), one handle (small box) per door.
    /// Part ids: "left-side", "right-side", "bottom", "top", "back", "shelf-1"..., "door-1"..., "handle-1"...
    public static func cabinet(name: String, width: Double, height: Double, depth: Double, thickness: Double = 1.8,
                               shelves: Int = 2, doors: Int = 2, body: PartMaterial, facade: PartMaterial,
                               handle: PartMaterial) throws -> FurnitureRecipe {
        try buildCabinet(name: name, width: width, height: height, depth: depth, thickness: thickness,
                         shelves: shelves, doors: doors, body: body, facade: facade, handle: handle)
    }

    /// Table: top + 4 legs (square, `legSize`), legs inset by `legInset`.
    public static func table(name: String, width: Double, height: Double, depth: Double, topThickness: Double = 3,
                             legSize: Double = 5, legInset: Double = 3, top: PartMaterial, legs: PartMaterial) throws -> FurnitureRecipe {
        try buildTable(name: name, width: width, height: height, depth: depth, topThickness: topThickness,
                       legSize: legSize, legInset: legInset, top: top, legs: legs)
    }
}

/// Placing and re-editing custom pieces inside a document. app-meta.json layout (formatVersion 1):
/// {"formatVersion":1,"pieces":{"<pieceId>":{"recipe":<FurnitureRecipe>,"bundle":"<dir>","bakedDigest":"<sha1 hex of obj>"}}}
/// Unknown keys in app-meta.json are kept.
public enum FurnitureBaking {
    /// Bakes the recipe into a new content bundle (<dir>/model.obj + model.mtl via addContentBundle), inserts a
    /// <pieceOfFurniture id="pieceOfFurniture-<uuid>" name=… model="<dir>/model.obj" x y elevation angle width depth
    /// height (= recipe bounds) movable="true"/> as the last furniture element of <home> (before labels/dimension
    /// lines if any, else at the end), on `level` if given, and records the recipe in app-meta. Returns the new id.
    public static func place(_ recipe: FurnitureRecipe, in document: inout Sh3dDocument, x: Double, y: Double,
                             angleDegrees: Double = 0, elevation: Double = 0, level: String? = nil) throws -> String {
        try placeImpl(recipe, in: &document, x: x, y: y, angleDegrees: angleDegrees, elevation: elevation, level: level)
    }

    /// Replaces the recipe of an existing custom piece: new bundle, old bundle entries removed, width/depth/height
    /// updated, x/y/angle/elevation/other attributes kept.
    public static func update(pieceId: String, recipe: FurnitureRecipe, in document: inout Sh3dDocument) throws {
        try updateImpl(pieceId: pieceId, recipe: recipe, in: &document)
    }

    public static func recipe(pieceId: String, in document: Sh3dDocument) throws -> FurnitureRecipe? {
        try recipeImpl(pieceId: pieceId, in: document)
    }
}
