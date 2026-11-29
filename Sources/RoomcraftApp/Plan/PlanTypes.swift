#if os(macOS)
import Foundation
import CoreGraphics
import RoomcraftCore

enum PlanToolMode: String, CaseIterable, Identifiable, Sendable {
    case select
    case hand
    case wall
    case room
    case dimension
    case text

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Sélection"
        case .hand: return "Main"
        case .wall: return "Murs"
        case .room: return "Pièces"
        case .dimension: return "Cotes"
        case .text: return "Textes"
        }
    }

    var shortcutHint: String {
        switch self {
        case .select: return "V ou Échap"
        case .hand: return "H"
        case .wall: return "W"
        case .room: return "R"
        case .dimension: return "D"
        case .text: return "T"
        }
    }
}

struct PlanGroup: Equatable, Sendable {
    var id: String
    var name: String?
    var level: String?
    var x: Double
    var y: Double
    var angle: Double
    var width: Double
    var depth: Double
    var height: Double
    var elevation: Double
    var directChildIds: [String]
    var leafPieceIds: [String]
}

struct PlanSegmentOverride: Equatable, Sendable {
    var start: PlanPoint
    var end: PlanPoint
}

struct PieceOverride: Equatable, Sendable {
    var x: Double
    var y: Double
    var angle: Double
    var width: Double
    var depth: Double
    var height: Double
    var elevation: Double

    init(from piece: HomePiece) {
        self.x = piece.x
        self.y = piece.y
        self.angle = piece.angle
        self.width = piece.width
        self.depth = piece.depth
        self.height = piece.height
        self.elevation = piece.elevation
    }

    init(from group: PlanGroup) {
        self.x = group.x
        self.y = group.y
        self.angle = group.angle
        self.width = group.width
        self.depth = group.depth
        self.height = group.height
        self.elevation = group.elevation
    }

    func applied(to piece: HomePiece) -> HomePiece {
        var copy = piece
        copy.x = x
        copy.y = y
        copy.angle = angle
        copy.width = width
        copy.depth = depth
        copy.height = height
        copy.elevation = elevation
        return copy
    }

    func applied(to group: PlanGroup) -> PlanGroup {
        var copy = group
        copy.x = x
        copy.y = y
        copy.angle = angle
        copy.width = width
        copy.depth = depth
        copy.height = height
        copy.elevation = elevation
        return copy
    }
}

struct WallEndpointOverride: Equatable, Sendable {
    var start: PlanPoint
    var end: PlanPoint
}

enum PlanHandleKind: Equatable, Sendable {
    case pieceRotate(pieceId: String)
    case pieceElevation(pieceId: String)
    case pieceHeight(pieceId: String)
    case pieceResize(pieceId: String)
    case wallStart(wallId: String)
    case wallEnd(wallId: String)
    case roomVertex(roomId: String, index: Int)
}

struct PlanValueBubble: Equatable, Sendable {
    var screenPoint: CGPoint
    var text: String
}

struct PlanOverlayPreview: Equatable, Sendable {
    var wallChainPoints: [PlanPoint] = []
    var wallCursorEnd: PlanPoint?
    var wallThickness: Double = 10.0
    var wallSnappedToEndpoint: PlanPoint?

    var roomPoints: [PlanPoint] = []
    var roomCursorPoint: PlanPoint?

    var dimensionStart: PlanPoint?
    var dimensionEnd: PlanPoint?
    var dimensionOffset: Double = 0.0
    var dimensionStage: DimensionPreviewStage = .idle

    var snapGuides: [SnapGuide] = []
    var valueBubble: PlanValueBubble?
    var ghostPieces: [HomePiece] = []
    var marqueeRect: CGRect?

    enum DimensionPreviewStage: Equatable, Sendable {
        case idle
        case pickingEnd
        case pickingOffset
    }
}

enum PlanEditableElement: Identifiable, Equatable {
    case piece(HomePiece)
    case group(PlanGroup)
    case wall(HomeWall)
    case room(HomeRoom)
    case label(HomeLabel)
    case dimensionLine(HomeDimensionLine)

    var id: String {
        switch self {
        case .piece(let p): return "piece:\(p.id)"
        case .group(let g): return "group:\(g.id)"
        case .wall(let w): return "wall:\(w.id)"
        case .room(let r): return "room:\(r.id)"
        case .label(let l): return "label:\(l.id)"
        case .dimensionLine(let d): return "dimensionLine:\(d.id)"
        }
    }
}

struct PendingLabelPlacement: Identifiable, Equatable {
    let id = UUID()
    var worldPoint: PlanPoint
    var screenPoint: CGPoint
}

final class PlanResultBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ value: T) {
        self.storage = value
    }

    func set(_ value: T) {
        lock.lock()
        storage = value
        lock.unlock()
    }

    func get() -> T {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
#endif
