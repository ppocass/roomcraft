import Foundation

/// Creation / deletion / duplication in Home.xml (plan tools, copy-paste, MCP). New ids: "<element>-<lowercase uuid>"
/// like SH3D ("wall-0b8b...", "room-...", "pieceOfFurniture-..."). Numbers via sh3dNumber. Elements are inserted
/// in SH3D's document order: furniture/doors (pieceOfFurniture, doorOrWindow, light, shelfUnit, furnitureGroup),
/// then walls, then rooms, polylines, dimensionLines, labels: a new element goes right after the last element of
/// its own kind, else before the first element of a later kind, else at the end of <home>.
/// All functions throw HomeError.unknownId for an unknown id and leave the document unchanged on error.
public struct NewWall: Equatable, Sendable {
    public var start: PlanPoint
    public var end: PlanPoint
    public var thickness: Double
    public var height: Double?          // nil = home wallHeight
    public var level: String?
    public init(start: PlanPoint, end: PlanPoint, thickness: Double, height: Double? = nil, level: String? = nil) {
        self.start = start; self.end = end; self.thickness = thickness; self.height = height; self.level = level
    }
}

public extension XDocument {
    /// Adds one wall. joinStartTo / joinEndTo: id of an existing wall whose start or end point is within 0.5 cm of
    /// the new wall's start / end: sets wallAtStart / wallAtEnd on the new wall AND the reciprocal attribute
    /// (wallAtStart if the other wall's start is the shared point, else wallAtEnd) on the other wall.
    /// Throws HomeError.badAttribute if the join point does not match. Returns the new id.
    mutating func addWall(_ wall: NewWall, joinStartTo: String? = nil, joinEndTo: String? = nil) throws -> String {
        fatalError("TODO: addWall")
    }

    /// Wall tool: one wall per segment of `points`, each joined to the previous one; closed = last joined to first
    /// (needs >= 3 points). Returns ids in order.
    mutating func addWalls(points: [PlanPoint], closed: Bool, thickness: Double, height: Double? = nil,
                           level: String? = nil) throws -> [String] {
        fatalError("TODO: addWalls")
    }

    mutating func addRoom(points: [PlanPoint], name: String? = nil, level: String? = nil) throws -> String {
        fatalError("TODO: addRoom")
    }

    mutating func addDimensionLine(start: PlanPoint, end: PlanPoint, offset: Double, level: String? = nil) throws -> String {
        fatalError("TODO: addDimensionLine")
    }

    /// <label id x y level><text>…</text></label>
    mutating func addLabel(text: String, at point: PlanPoint, level: String? = nil) throws -> String {
        fatalError("TODO: addLabel")
    }

    /// Removes the elements (searched recursively, groups included). Any wallAtStart / wallAtEnd pointing to a removed
    /// wall is removed from the remaining walls. Duplicate ids ignored.
    mutating func deleteElements(_ ids: [String]) throws {
        fatalError("TODO: deleteElements")
    }

    /// Deep copies with fresh ids (children of groups too), moved by (dx, dy), inserted after the originals' kind
    /// block. Walls copied together keep their joins between copies; joins to non-copied walls are dropped.
    /// Returns the new ids in the order of `ids`.
    mutating func duplicateElements(_ ids: [String], dx: Double, dy: Double) throws -> [String] {
        fatalError("TODO: duplicateElements")
    }

    mutating func setPieceElevation(id: String, elevation: Double) throws {
        fatalError("TODO: setPieceElevation")
    }

    /// XML fragment for the clipboard: <roomcraftClipboard version="1"> + copies of the elements </roomcraftClipboard>.
    func copyFragment(_ ids: [String]) throws -> String {
        fatalError("TODO: copyFragment")
    }

    /// Pastes a fragment made by copyFragment: fresh ids, moved by (dx, dy), level replaced by `level` (nil = removed).
    /// Throws XMLCodecError / HomeError.notAHome if the text is not a clipboard fragment. Returns new ids.
    mutating func pasteFragment(_ xml: String, dx: Double, dy: Double, level: String?) throws -> [String] {
        fatalError("TODO: pasteFragment")
    }
}

public enum RoomDetection {
    /// Like SH3D's room tool double-click: the closed area containing `point`, bounded by the wall outlines
    /// (WallGeometry.outlines) of `walls` (caller filters by level). Returns the polygon (no duplicate closing point,
    /// collinear points removed, SH3D winding) or nil if the point is inside a wall or the area is not closed.
    public static func roomPolygon(at point: PlanPoint, walls: [WallGeometryInput]) -> [PlanPoint]? {
        fatalError("TODO: roomPolygon")
    }
}
