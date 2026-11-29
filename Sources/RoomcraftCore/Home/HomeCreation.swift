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
        guard root.name == "home" else { throw HomeError.notAHome }
        let newId = Self.freshSh3dId(for: "wall")
        guard wall.start.x.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "xStart") }
        guard wall.start.y.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "yStart") }
        guard wall.end.x.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "xEnd") }
        guard wall.end.y.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "yEnd") }
        guard wall.thickness.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "thickness") }
        if let h = wall.height, !h.isFinite {
            throw HomeError.badAttribute(elementId: newId, attribute: "height")
        }

        var copy = self
        var newWall = XElement(name: "wall")
        newWall.setAttribute("id", newId)
        if let level = wall.level {
            newWall.setAttribute("level", level)
        }

        if let joinStartId = joinStartTo {
            let reciprocal = try copy.resolveWallJoin(
                targetWallId: joinStartId,
                point: wall.start,
                newWallId: newId,
                newWallAttr: "wallAtStart"
            )
            newWall.setAttribute("wallAtStart", joinStartId)
            try copy.updateElement(id: joinStartId) { target in
                target.setAttribute(reciprocal, newId)
            }
        }

        if let joinEndId = joinEndTo {
            let reciprocal = try copy.resolveWallJoin(
                targetWallId: joinEndId,
                point: wall.end,
                newWallId: newId,
                newWallAttr: "wallAtEnd"
            )
            newWall.setAttribute("wallAtEnd", joinEndId)
            try copy.updateElement(id: joinEndId) { target in
                target.setAttribute(reciprocal, newId)
            }
        }

        newWall.setAttribute("xStart", sh3dNumber(wall.start.x))
        newWall.setAttribute("yStart", sh3dNumber(wall.start.y))
        newWall.setAttribute("xEnd", sh3dNumber(wall.end.x))
        newWall.setAttribute("yEnd", sh3dNumber(wall.end.y))
        if let height = wall.height {
            newWall.setAttribute("height", sh3dNumber(height))
        }
        newWall.setAttribute("thickness", sh3dNumber(wall.thickness))

        copy.insertInSH3DOrder(newWall)
        self = copy
        return newId
    }

    /// Wall tool: one wall per segment of `points`, each joined to the previous one; closed = last joined to first
    /// (needs >= 3 points). Returns ids in order.
    mutating func addWalls(points: [PlanPoint], closed: Bool, thickness: Double, height: Double? = nil,
                           level: String? = nil) throws -> [String] {
        guard root.name == "home" else { throw HomeError.notAHome }
        let minPoints = closed ? 3 : 2
        guard points.count >= minPoints else {
            throw HomeError.badAttribute(elementId: root.attribute("id") ?? "home", attribute: "points")
        }

        var copy = self
        var ids: [String] = []
        ids.reserveCapacity(closed ? points.count : points.count - 1)

        for i in 0..<(points.count - 1) {
            let id = try copy.addWall(
                NewWall(start: points[i], end: points[i + 1], thickness: thickness, height: height, level: level),
                joinStartTo: ids.last
            )
            ids.append(id)
        }

        if closed {
            let lastId = try copy.addWall(
                NewWall(start: points[points.count - 1], end: points[0], thickness: thickness, height: height, level: level),
                joinStartTo: ids.last,
                joinEndTo: ids.first
            )
            ids.append(lastId)
        }

        self = copy
        return ids
    }

    mutating func addRoom(points: [PlanPoint], name: String? = nil, level: String? = nil) throws -> String {
        guard root.name == "home" else { throw HomeError.notAHome }
        let newId = Self.freshSh3dId(for: "room")
        guard points.count >= 3, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else {
            throw HomeError.badAttribute(elementId: newId, attribute: "points")
        }

        var room = XElement(name: "room")
        room.setAttribute("id", newId)
        if let level {
            room.setAttribute("level", level)
        }
        if let name {
            room.setAttribute("name", name)
        }
        for pt in points {
            let pointEl = XElement(
                name: "point",
                attributes: [
                    XAttribute("x", sh3dNumber(pt.x)),
                    XAttribute("y", sh3dNumber(pt.y)),
                ]
            )
            room.children.append(.element(pointEl))
        }

        insertInSH3DOrder(room)
        return newId
    }

    mutating func addDimensionLine(start: PlanPoint, end: PlanPoint, offset: Double, level: String? = nil) throws -> String {
        guard root.name == "home" else { throw HomeError.notAHome }
        let newId = Self.freshSh3dId(for: "dimensionLine")
        guard start.x.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "xStart") }
        guard start.y.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "yStart") }
        guard end.x.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "xEnd") }
        guard end.y.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "yEnd") }
        guard offset.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "offset") }

        var dim = XElement(name: "dimensionLine")
        dim.setAttribute("id", newId)
        if let level {
            dim.setAttribute("level", level)
        }
        dim.setAttribute("xStart", sh3dNumber(start.x))
        dim.setAttribute("yStart", sh3dNumber(start.y))
        dim.setAttribute("xEnd", sh3dNumber(end.x))
        dim.setAttribute("yEnd", sh3dNumber(end.y))
        dim.setAttribute("offset", sh3dNumber(offset))

        insertInSH3DOrder(dim)
        return newId
    }

    /// <label id x y level><text>…</text></label>
    mutating func addLabel(text: String, at point: PlanPoint, level: String? = nil) throws -> String {
        guard root.name == "home" else { throw HomeError.notAHome }
        let newId = Self.freshSh3dId(for: "label")
        guard point.x.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "x") }
        guard point.y.isFinite else { throw HomeError.badAttribute(elementId: newId, attribute: "y") }

        var label = XElement(name: "label")
        label.setAttribute("id", newId)
        if let level {
            label.setAttribute("level", level)
        }
        label.setAttribute("x", sh3dNumber(point.x))
        label.setAttribute("y", sh3dNumber(point.y))
        label.children.append(.element(XElement(name: "text", children: [.text(text)])))

        insertInSH3DOrder(label)
        return newId
    }

    /// Removes the elements (searched recursively, groups included). Any wallAtStart / wallAtEnd pointing to a removed
    /// wall is removed from the remaining walls. Duplicate ids ignored.
    mutating func deleteElements(_ ids: [String]) throws {
        guard root.name == "home" else { throw HomeError.notAHome }
        for id in ids where element(id: id) == nil {
            throw HomeError.unknownId(id)
        }
        guard !ids.isEmpty else { return }

        var copy = self
        var removedIds = Set<String>()
        Self.removeElements(in: &copy.root, targetIds: Set(ids), removedIds: &removedIds)
        if !removedIds.isEmpty {
            Self.clearDanglingWallJoins(in: &copy.root, removedIds: removedIds)
        }
        self = copy
    }

    /// Deep copies with fresh ids (children of groups too), moved by (dx, dy), inserted after the originals' kind
    /// block. Walls copied together keep their joins between copies; joins to non-copied walls are dropped.
    /// Returns the new ids in the order of `ids`.
    mutating func duplicateElements(_ ids: [String], dx: Double, dy: Double) throws -> [String] {
        guard root.name == "home" else { throw HomeError.notAHome }
        let homeId = root.attribute("id") ?? "home"
        guard dx.isFinite else { throw HomeError.badAttribute(elementId: homeId, attribute: "dx") }
        guard dy.isFinite else { throw HomeError.badAttribute(elementId: homeId, attribute: "dy") }

        var originals: [XElement] = []
        originals.reserveCapacity(ids.count)
        for id in ids {
            guard let el = element(id: id) else {
                throw HomeError.unknownId(id)
            }
            originals.append(el)
        }

        var copy = self
        let newIds = try copy.copyAndInsertElements(
            originals,
            dx: dx,
            dy: dy,
            replaceLevel: nil,
            shouldReplaceLevel: false
        )
        self = copy
        return newIds
    }

    mutating func setPieceElevation(id: String, elevation: Double) throws {
        guard root.name == "home" else { throw HomeError.notAHome }
        guard elevation.isFinite else { throw HomeError.badAttribute(elementId: id, attribute: "elevation") }
        try updateElement(id: id) { el in
            el.setAttribute("elevation", sh3dNumber(elevation))
        }
    }

    /// XML fragment for the clipboard: <roomcraftClipboard version="1"> + copies of the elements </roomcraftClipboard>.
    func copyFragment(_ ids: [String]) throws -> String {
        guard root.name == "home" else { throw HomeError.notAHome }
        var elements: [XElement] = []
        elements.reserveCapacity(ids.count)
        for id in ids {
            guard let el = element(id: id) else {
                throw HomeError.unknownId(id)
            }
            elements.append(el)
        }
        let clipboard = XElement(
            name: "roomcraftClipboard",
            attributes: [XAttribute("version", "1")],
            children: elements.map { .element($0) }
        )
        let data = XMLCodec.serialize(XDocument(root: clipboard))
        return String(decoding: data, as: UTF8.self)
    }

    /// Pastes a fragment made by copyFragment: fresh ids, moved by (dx, dy), level replaced by `level` (nil = removed).
    /// Throws XMLCodecError / HomeError.notAHome if the text is not a clipboard fragment. Returns new ids.
    mutating func pasteFragment(_ xml: String, dx: Double, dy: Double, level: String?) throws -> [String] {
        guard root.name == "home" else { throw HomeError.notAHome }
        let homeId = root.attribute("id") ?? "home"
        guard dx.isFinite else { throw HomeError.badAttribute(elementId: homeId, attribute: "dx") }
        guard dy.isFinite else { throw HomeError.badAttribute(elementId: homeId, attribute: "dy") }

        let parsed = try XMLCodec.parse(Data(xml.utf8))
        guard parsed.root.name == "roomcraftClipboard",
              (parsed.root.attribute("version") ?? "1") == "1" else {
            throw HomeError.notAHome
        }

        let items = parsed.root.childElements
        for item in items where Self.sh3dKindOrder(item.name) == nil {
            throw HomeError.notAHome
        }

        var copy = self
        let newIds = try copy.copyAndInsertElements(
            items,
            dx: dx,
            dy: dy,
            replaceLevel: level,
            shouldReplaceLevel: true
        )
        self = copy
        return newIds
    }
}

public enum RoomDetection {
    /// Like SH3D's room tool double-click: the closed area containing `point`, bounded by the wall outlines
    /// (WallGeometry.outlines) of `walls` (caller filters by level). Returns the polygon (no duplicate closing point,
    /// collinear points removed, SH3D winding) or nil if the point is inside a wall or the area is not closed.
    public static func roomPolygon(at point: PlanPoint, walls: [WallGeometryInput]) -> [PlanPoint]? {
        roomPolygonImpl(at: point, walls: walls)
    }
}

/// Furniture groups, SH3D semantics (HomeFurnitureGroup): children keep ABSOLUTE coordinates in Home.xml; the group's
/// x/y/width/depth/height/elevation are the bounding box of its children (axis-aligned in the group's angle frame,
/// angle 0 at creation). Moving / rotating / resizing a group transforms its children (see movePiece etc.).
public extension XDocument {
    /// Wraps top-level pieces of the same level into <furnitureGroup id="furnitureGroup-<uuid>" name level x y angle
    /// width depth height elevation> inserted where the first of them was. Throws HomeError.badAttribute if an id is
    /// not a top-level piece (pieceOfFurniture, doorOrWindow, light, shelfUnit, furnitureGroup) or levels differ,
    /// HomeError.unknownId for unknown ids. Needs >= 2 ids. Returns the group id.
    mutating func groupPieces(_ ids: [String], name: String) throws -> String {
        fatalError("TODO: groupPieces")
    }

    /// Puts the children back at the group's place (absolute coordinates unchanged), removes the group,
    /// returns the children ids in order.
    mutating func ungroupPieces(_ groupId: String) throws -> [String] {
        fatalError("TODO: ungroupPieces")
    }
}
