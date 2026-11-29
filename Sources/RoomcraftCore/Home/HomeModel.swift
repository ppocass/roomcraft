import Foundation

// Typed, read-only snapshot of Home.xml. The XDocument stays the source of truth:
// edits go through HomeEditing (below), never by re-serializing a snapshot.
// Units: centimeters, angles in radians, as in Home.xml. Read docs/sh3d-format-notes.md for the archive rules.

public struct HomeBaseboard: Codable, Equatable, Sendable {
    public var thickness: Double
    public var height: Double
    public var color: UInt32?      // Home.xml color attribute, hex AARRGGBB ("00FFFFFF")
    public var texture: Bool       // true if the <baseboard> has a <texture> child
    public init(thickness: Double, height: Double, color: UInt32? = nil, texture: Bool = false) {
        self.thickness = thickness; self.height = height; self.color = color; self.texture = texture
    }
}

public struct HomeLevel: Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var elevation: Double
    public var floorThickness: Double
    public var height: Double
    public var elevationIndex: Int
}

public struct HomeWall: Codable, Equatable, Sendable {
    public var id: String
    public var level: String?
    public var start: PlanPoint
    public var end: PlanPoint
    public var thickness: Double
    public var height: Double?        // nil = home wallHeight
    public var heightAtEnd: Double?
    public var arcExtent: Double?
    public var wallAtStart: String?
    public var wallAtEnd: String?
    public var leftSideColor: UInt32?
    public var rightSideColor: UInt32?
    public var leftBaseboard: HomeBaseboard?   // <baseboard attribute='leftSideBaseboard'>
    public var rightBaseboard: HomeBaseboard?  // <baseboard attribute='rightSideBaseboard'>
}

public struct HomeRoom: Codable, Equatable, Sendable {
    public var id: String
    public var level: String?
    public var name: String?
    public var points: [PlanPoint]   // <point x y/> children in order
    public var floorVisible: Bool    // attribute floorVisible, default true
    public var ceilingVisible: Bool  // attribute ceilingVisible, default true
    public var floorColor: UInt32?
    public var ceilingColor: UInt32?
}

public enum HomePieceKind: String, Codable, Equatable, Sendable {
    case furniture       // <pieceOfFurniture>
    case doorOrWindow    // <doorOrWindow>
    case light           // <light>
    case shelfUnit       // <shelfUnit> (SH3D 7.x furniture with shelves)
}

public struct HomePiece: Codable, Equatable, Sendable {
    public var id: String
    public var kind: HomePieceKind
    public var level: String?        // inherited from the enclosing <furnitureGroup> if absent
    public var name: String?
    public var x: Double
    public var y: Double
    public var elevation: Double     // default 0
    public var angle: Double         // default 0
    public var width: Double
    public var depth: Double
    public var height: Double
    public var model: String?        // archive entry path, e.g. "0/cube.obj"
    public var color: UInt32?
    public var visible: Bool         // attribute visible, default true
    public var modelMirrored: Bool   // default false
    public var groupPath: [String]   // ids of enclosing <furnitureGroup>s, outermost first; [] at top level
}

public struct HomeLabel: Codable, Equatable, Sendable {
    public var id: String
    public var level: String?
    public var x: Double
    public var y: Double
    public var text: String          // content of the <text> child
}

public struct HomeDimensionLine: Codable, Equatable, Sendable {
    public var id: String
    public var level: String?
    public var start: PlanPoint
    public var end: PlanPoint
    public var offset: Double
}

public struct HomeSnapshot: Codable, Equatable, Sendable {
    public var name: String?
    public var version: Int?
    public var wallHeight: Double?
    public var levels: [HomeLevel]
    public var walls: [HomeWall]
    public var rooms: [HomeRoom]
    public var pieces: [HomePiece]   // flattened in document order (groups recursively)
    public var labels: [HomeLabel]
    public var dimensionLines: [HomeDimensionLine]
    public var polylineCount: Int

    /// Root must be <home>, else throws HomeError.notAHome. Missing required numeric attribute -> HomeError.badAttribute.
    public init(xml: XDocument) throws {
        let root = xml.root
        guard root.name == "home" else {
            throw HomeError.notAHome
        }
        let homeId = root.attribute("id") ?? "home"
        self.name = root.attribute("name")
        if let versionAttr = root.attribute("version") {
            guard let parsedVersion = Int(versionAttr.trimmingCharacters(in: .whitespaces)) else {
                throw HomeError.badAttribute(elementId: homeId, attribute: "version")
            }
            self.version = parsedVersion
        } else {
            self.version = nil
        }
        self.wallHeight = try Self.optionalNumber(root, "wallHeight", elementId: homeId)

        var parsedLevels: [HomeLevel] = []
        var parsedWalls: [HomeWall] = []
        var parsedRooms: [HomeRoom] = []
        var parsedPieces: [HomePiece] = []
        var parsedLabels: [HomeLabel] = []
        var parsedDimensionLines: [HomeDimensionLine] = []
        var parsedPolylineCount = 0

        for child in root.childElements {
            switch child.name {
            case "level":
                parsedLevels.append(try Self.parseLevel(child))
            case "wall":
                parsedWalls.append(try Self.parseWall(child))
            case "room":
                parsedRooms.append(try Self.parseRoom(child))
            case "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit", "furnitureGroup":
                try Self.collectPieces(child, inheritedLevel: nil, groupPath: [], into: &parsedPieces)
            case "label":
                parsedLabels.append(try Self.parseLabel(child))
            case "dimensionLine":
                parsedDimensionLines.append(try Self.parseDimensionLine(child))
            case "polyline":
                parsedPolylineCount += 1
            default:
                break
            }
        }

        self.levels = parsedLevels
        self.walls = parsedWalls
        self.rooms = parsedRooms
        self.pieces = parsedPieces
        self.labels = parsedLabels
        self.dimensionLines = parsedDimensionLines
        self.polylineCount = parsedPolylineCount
    }

    private static func requiredNumber(_ element: XElement, _ attribute: String, elementId: String) throws -> Double {
        guard let value = sh3dParseNumber(element.attribute(attribute)), value.isFinite else {
            throw HomeError.badAttribute(elementId: elementId, attribute: attribute)
        }
        return value
    }

    private static func optionalNumber(_ element: XElement, _ attribute: String, elementId: String) throws -> Double? {
        guard let raw = element.attribute(attribute) else { return nil }
        guard let value = sh3dParseNumber(raw), value.isFinite else {
            throw HomeError.badAttribute(elementId: elementId, attribute: attribute)
        }
        return value
    }

    private static func optionalColor(_ element: XElement, _ attribute: String, elementId: String) throws -> UInt32? {
        guard let raw = element.attribute(attribute) else { return nil }
        guard let value = UInt32(raw.trimmingCharacters(in: .whitespaces), radix: 16) else {
            throw HomeError.badAttribute(elementId: elementId, attribute: attribute)
        }
        return value
    }

    private static func optionalBool(_ element: XElement, _ attribute: String, defaultValue: Bool, elementId: String) throws -> Bool {
        guard let raw = element.attribute(attribute) else { return defaultValue }
        switch raw.trimmingCharacters(in: .whitespaces) {
        case "true": return true
        case "false": return false
        default: throw HomeError.badAttribute(elementId: elementId, attribute: attribute)
        }
    }

    private static func parseLevel(_ el: XElement) throws -> HomeLevel {
        let id = el.attribute("id") ?? ""
        let name = el.attribute("name") ?? ""
        let elevation = try requiredNumber(el, "elevation", elementId: id)
        let floorThickness = try requiredNumber(el, "floorThickness", elementId: id)
        let height = try requiredNumber(el, "height", elementId: id)
        let elevationIndex: Int
        if let rawIndex = el.attribute("elevationIndex") {
            guard let parsed = Int(rawIndex.trimmingCharacters(in: .whitespaces)) else {
                throw HomeError.badAttribute(elementId: id, attribute: "elevationIndex")
            }
            elevationIndex = parsed
        } else {
            elevationIndex = -1
        }
        return HomeLevel(
            id: id,
            name: name,
            elevation: elevation,
            floorThickness: floorThickness,
            height: height,
            elevationIndex: elevationIndex
        )
    }

    private static func parseWall(_ el: XElement) throws -> HomeWall {
        let id = el.attribute("id") ?? ""
        let xStart = try requiredNumber(el, "xStart", elementId: id)
        let yStart = try requiredNumber(el, "yStart", elementId: id)
        let xEnd = try requiredNumber(el, "xEnd", elementId: id)
        let yEnd = try requiredNumber(el, "yEnd", elementId: id)
        let thickness = try requiredNumber(el, "thickness", elementId: id)
        let height = try optionalNumber(el, "height", elementId: id)
        let heightAtEnd = try optionalNumber(el, "heightAtEnd", elementId: id)
        let arcExtent = try optionalNumber(el, "arcExtent", elementId: id)
        let leftSideColor = try optionalColor(el, "leftSideColor", elementId: id)
        let rightSideColor = try optionalColor(el, "rightSideColor", elementId: id)

        var leftBaseboard: HomeBaseboard?
        var rightBaseboard: HomeBaseboard?
        for bb in el.elements(named: "baseboard") {
            let sideAttr = bb.attribute("attribute")
            let parsed = try parseBaseboard(bb, wallId: id)
            if sideAttr == "leftSideBaseboard" {
                leftBaseboard = parsed
            } else if sideAttr == "rightSideBaseboard" {
                rightBaseboard = parsed
            }
        }

        return HomeWall(
            id: id,
            level: el.attribute("level"),
            start: PlanPoint(x: xStart, y: yStart),
            end: PlanPoint(x: xEnd, y: yEnd),
            thickness: thickness,
            height: height,
            heightAtEnd: heightAtEnd,
            arcExtent: arcExtent,
            wallAtStart: el.attribute("wallAtStart"),
            wallAtEnd: el.attribute("wallAtEnd"),
            leftSideColor: leftSideColor,
            rightSideColor: rightSideColor,
            leftBaseboard: leftBaseboard,
            rightBaseboard: rightBaseboard
        )
    }

    private static func parseBaseboard(_ el: XElement, wallId: String) throws -> HomeBaseboard {
        let bbId = el.attribute("id") ?? wallId
        let thickness = try requiredNumber(el, "thickness", elementId: bbId)
        let height = try requiredNumber(el, "height", elementId: bbId)
        let color = try optionalColor(el, "color", elementId: bbId)
        let hasTexture = !el.elements(named: "texture").isEmpty
        return HomeBaseboard(thickness: thickness, height: height, color: color, texture: hasTexture)
    }

    private static func parseRoom(_ el: XElement) throws -> HomeRoom {
        let id = el.attribute("id") ?? ""
        var points: [PlanPoint] = []
        for pt in el.elements(named: "point") {
            let x = try requiredNumber(pt, "x", elementId: id)
            let y = try requiredNumber(pt, "y", elementId: id)
            points.append(PlanPoint(x: x, y: y))
        }
        let floorVisible = try optionalBool(el, "floorVisible", defaultValue: true, elementId: id)
        let ceilingVisible = try optionalBool(el, "ceilingVisible", defaultValue: true, elementId: id)
        let floorColor = try optionalColor(el, "floorColor", elementId: id)
        let ceilingColor = try optionalColor(el, "ceilingColor", elementId: id)
        return HomeRoom(
            id: id,
            level: el.attribute("level"),
            name: el.attribute("name"),
            points: points,
            floorVisible: floorVisible,
            ceilingVisible: ceilingVisible,
            floorColor: floorColor,
            ceilingColor: ceilingColor
        )
    }

    private static func collectPieces(
        _ el: XElement,
        inheritedLevel: String?,
        groupPath: [String],
        into pieces: inout [HomePiece]
    ) throws {
        if el.name == "furnitureGroup" {
            let groupId = el.attribute("id") ?? ""
            let effectiveLevel = el.attribute("level") ?? inheritedLevel
            let nextPath = groupPath + [groupId]
            for child in el.childElements {
                switch child.name {
                case "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit", "furnitureGroup":
                    try collectPieces(child, inheritedLevel: effectiveLevel, groupPath: nextPath, into: &pieces)
                default:
                    break
                }
            }
            return
        }

        let kind: HomePieceKind
        switch el.name {
        case "pieceOfFurniture": kind = .furniture
        case "doorOrWindow": kind = .doorOrWindow
        case "light": kind = .light
        case "shelfUnit": kind = .shelfUnit
        default: return
        }

        let id = el.attribute("id") ?? ""
        let x = try requiredNumber(el, "x", elementId: id)
        let y = try requiredNumber(el, "y", elementId: id)
        let elevation = try optionalNumber(el, "elevation", elementId: id) ?? 0
        let angle = try optionalNumber(el, "angle", elementId: id) ?? 0
        let width = try requiredNumber(el, "width", elementId: id)
        let depth = try requiredNumber(el, "depth", elementId: id)
        let height = try requiredNumber(el, "height", elementId: id)
        let color = try optionalColor(el, "color", elementId: id)
        let visible = try optionalBool(el, "visible", defaultValue: true, elementId: id)
        let modelMirrored = try optionalBool(el, "modelMirrored", defaultValue: false, elementId: id)

        pieces.append(HomePiece(
            id: id,
            kind: kind,
            level: el.attribute("level") ?? inheritedLevel,
            name: el.attribute("name"),
            x: x,
            y: y,
            elevation: elevation,
            angle: angle,
            width: width,
            depth: depth,
            height: height,
            model: el.attribute("model"),
            color: color,
            visible: visible,
            modelMirrored: modelMirrored,
            groupPath: groupPath
        ))
    }

    private static func parseLabel(_ el: XElement) throws -> HomeLabel {
        let id = el.attribute("id") ?? ""
        let x = try requiredNumber(el, "x", elementId: id)
        let y = try requiredNumber(el, "y", elementId: id)
        var text = ""
        if let textEl = el.elements(named: "text").first {
            for node in textEl.children {
                switch node {
                case .text(let s), .cdata(let s):
                    text += s
                default:
                    break
                }
            }
        }
        return HomeLabel(id: id, level: el.attribute("level"), x: x, y: y, text: text)
    }

    private static func parseDimensionLine(_ el: XElement) throws -> HomeDimensionLine {
        let id = el.attribute("id") ?? ""
        let xStart = try requiredNumber(el, "xStart", elementId: id)
        let yStart = try requiredNumber(el, "yStart", elementId: id)
        let xEnd = try requiredNumber(el, "xEnd", elementId: id)
        let yEnd = try requiredNumber(el, "yEnd", elementId: id)
        let offset = try requiredNumber(el, "offset", elementId: id)
        return HomeDimensionLine(
            id: id,
            level: el.attribute("level"),
            start: PlanPoint(x: xStart, y: yStart),
            end: PlanPoint(x: xEnd, y: yEnd),
            offset: offset
        )
    }
}

public enum HomeError: Error, Equatable {
    case notAHome
    case noHomeXML                 // archive has only the Java-serialized "Home" entry (SH3D < 5.3): unsupported
    case badAttribute(elementId: String, attribute: String)
    case unknownId(String)
}

public enum BaseboardSide: String, Codable, Sendable { case left, right }

/// In-place edits of Home.xml. Numbers are written with sh3dNumber(). Unknown attributes/children are kept.
/// Every function throws HomeError.unknownId if no element has that id attribute (searched recursively).
public extension XDocument {
    func element(id: String) -> XElement? {
        Self.findElement(in: root, id: id)
    }

    /// Applies `change` to the element with this id, wherever it is in the tree.
    mutating func updateElement(id: String, _ change: (inout XElement) throws -> Void) throws {
        let found = try Self.mutateElement(in: &root, id: id, change)
        if !found {
            throw HomeError.unknownId(id)
        }
    }

    /// Sets x/y (and angle if given) of a pieceOfFurniture / doorOrWindow / light / furnitureGroup.
    mutating func movePiece(id: String, x: Double, y: Double, angle: Double? = nil) throws {
        try updateElement(id: id) { el in
            el.setAttribute("x", sh3dNumber(x))
            el.setAttribute("y", sh3dNumber(y))
            if let angle {
                el.setAttribute("angle", sh3dNumber(angle))
            }
        }
    }

    mutating func resizePiece(id: String, width: Double, depth: Double, height: Double) throws {
        try updateElement(id: id) { el in
            el.setAttribute("width", sh3dNumber(width))
            el.setAttribute("depth", sh3dNumber(depth))
            el.setAttribute("height", sh3dNumber(height))
        }
    }

    /// Sets xStart/yStart/xEnd/yEnd of a wall. Does NOT move joined walls (caller decides).
    mutating func moveWall(id: String, start: PlanPoint, end: PlanPoint) throws {
        try updateElement(id: id) { el in
            el.setAttribute("xStart", sh3dNumber(start.x))
            el.setAttribute("yStart", sh3dNumber(start.y))
            el.setAttribute("xEnd", sh3dNumber(end.x))
            el.setAttribute("yEnd", sh3dNumber(end.y))
        }
    }

    /// nil removes the <baseboard attribute='leftSideBaseboard|rightSideBaseboard'> child.
    /// Existing baseboard: thickness/height/color updated in place, other attributes and children kept.
    /// New baseboard is inserted as the last child of the wall. color nil removes the color attribute.
    mutating func setBaseboard(wallId: String, side: BaseboardSide, _ baseboard: HomeBaseboard?) throws {
        let attrValue = side == .left ? "leftSideBaseboard" : "rightSideBaseboard"
        try updateElement(id: wallId) { wall in
            if let bb = baseboard {
                let colorHex = bb.color.map(Self.formatColor)
                if let idx = wall.children.firstIndex(where: { node in
                    if case .element(let child) = node {
                        return child.name == "baseboard" && child.attribute("attribute") == attrValue
                    }
                    return false
                }), case .element(var existing) = wall.children[idx] {
                    existing.setAttribute("thickness", sh3dNumber(bb.thickness))
                    existing.setAttribute("height", sh3dNumber(bb.height))
                    existing.setAttribute("color", colorHex)
                    wall.children[idx] = .element(existing)
                } else {
                    var created = XElement(name: "baseboard")
                    created.setAttribute("attribute", attrValue)
                    created.setAttribute("thickness", sh3dNumber(bb.thickness))
                    created.setAttribute("height", sh3dNumber(bb.height))
                    if let colorHex {
                        created.setAttribute("color", colorHex)
                    }
                    wall.children.append(.element(created))
                }
            } else {
                wall.children.removeAll { node in
                    if case .element(let child) = node {
                        return child.name == "baseboard" && child.attribute("attribute") == attrValue
                    }
                    return false
                }
            }
        }
    }

    /// nil removes the name attribute.
    mutating func renameRoom(id: String, name: String?) throws {
        try updateElement(id: id) { el in
            el.setAttribute("name", name)
        }
    }

    private static func findElement(in element: XElement, id: String) -> XElement? {
        if element.attribute("id") == id {
            return element
        }
        for child in element.childElements {
            if let found = findElement(in: child, id: id) {
                return found
            }
        }
        return nil
    }

    private static func mutateElement(
        in element: inout XElement,
        id: String,
        _ change: (inout XElement) throws -> Void
    ) throws -> Bool {
        if element.attribute("id") == id {
            try change(&element)
            return true
        }
        for i in element.children.indices {
            if case .element(var child) = element.children[i] {
                if try mutateElement(in: &child, id: id, change) {
                    element.children[i] = .element(child)
                    return true
                }
            }
        }
        return false
    }

    private static func formatColor(_ color: UInt32) -> String {
        let hex = String(color, radix: 16, uppercase: true)
        if hex.count >= 8 { return hex }
        return String(repeating: "0", count: 8 - hex.count) + hex
    }
}
