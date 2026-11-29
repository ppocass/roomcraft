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
        fatalError("TODO: HomeSnapshot.init(xml:)")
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
        fatalError("TODO: XDocument.element(id:)")
    }

    /// Applies `change` to the element with this id, wherever it is in the tree.
    mutating func updateElement(id: String, _ change: (inout XElement) throws -> Void) throws {
        fatalError("TODO: XDocument.updateElement(id:_:)")
    }

    /// Sets x/y (and angle if given) of a pieceOfFurniture / doorOrWindow / light / furnitureGroup.
    mutating func movePiece(id: String, x: Double, y: Double, angle: Double? = nil) throws {
        fatalError("TODO: movePiece")
    }

    mutating func resizePiece(id: String, width: Double, depth: Double, height: Double) throws {
        fatalError("TODO: resizePiece")
    }

    /// Sets xStart/yStart/xEnd/yEnd of a wall. Does NOT move joined walls (caller decides).
    mutating func moveWall(id: String, start: PlanPoint, end: PlanPoint) throws {
        fatalError("TODO: moveWall")
    }

    /// nil removes the <baseboard attribute='leftSideBaseboard|rightSideBaseboard'> child.
    /// Existing baseboard: thickness/height/color updated in place, other attributes and children kept.
    /// New baseboard is inserted as the last child of the wall. color nil removes the color attribute.
    mutating func setBaseboard(wallId: String, side: BaseboardSide, _ baseboard: HomeBaseboard?) throws {
        fatalError("TODO: setBaseboard")
    }

    /// nil removes the name attribute.
    mutating func renameRoom(id: String, name: String?) throws {
        fatalError("TODO: renameRoom")
    }
}
