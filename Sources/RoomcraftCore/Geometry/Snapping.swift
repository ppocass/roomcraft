import Foundation

/// Magnetism for the plan editor (pure, Linux-testable). Distances in cm; the threshold comes from pixels so it
/// feels the same at every zoom. When settings.enabled is false every function returns its input unchanged
/// (that is what Cmd held during a drag does).
public struct SnapSettings: Equatable, Sendable {
    public var enabled: Bool
    public var pixelsPerCm: Double
    public var thresholdPixels: Double
    public var angleStepDegrees: Double
    public init(enabled: Bool = true, pixelsPerCm: Double, thresholdPixels: Double = 10, angleStepDegrees: Double = 15) {
        self.enabled = enabled; self.pixelsPerCm = pixelsPerCm
        self.thresholdPixels = thresholdPixels; self.angleStepDegrees = angleStepDegrees
    }
    public var thresholdCm: Double { thresholdPixels / pixelsPerCm }
}

/// Rotated rectangle of a piece on the plan. angle in radians (SH3D: clockwise on screen, y down);
/// the "back" side is the side at -depth/2 in the piece's local frame (SH3D convention).
public struct PieceFootprint: Equatable, Sendable {
    public var id: String
    public var center: PlanPoint
    public var width: Double
    public var depth: Double
    public var angle: Double
    public var isDoorOrWindow: Bool
    public init(id: String, center: PlanPoint, width: Double, depth: Double, angle: Double, isDoorOrWindow: Bool = false) {
        self.id = id; self.center = center; self.width = width; self.depth = depth; self.angle = angle
        self.isDoorOrWindow = isDoorOrWindow
    }
    /// 4 corners: back-left, back-right, front-right, front-left.
    public var corners: [PlanPoint] { cornersImpl() }
}

public enum SnapGuideKind: String, Sendable, Codable { case alignment, wall, length, angle }

/// Line to draw while dragging (pink alignment line, wall contact, temporary dimension).
public struct SnapGuide: Equatable, Sendable {
    public var kind: SnapGuideKind
    public var from: PlanPoint
    public var to: PlanPoint
    public var label: String?
    public init(kind: SnapGuideKind, from: PlanPoint, to: PlanPoint, label: String? = nil) {
        self.kind = kind; self.from = from; self.to = to; self.label = label
    }
}

public struct PieceSnap: Equatable, Sendable {
    public var center: PlanPoint
    public var angle: Double
    public var depth: Double?          // doors/windows: set to the wall thickness
    public var wallId: String?         // wall it was snapped against / into
    public var guides: [SnapGuide]
}

public struct WallEndSnap: Equatable, Sendable {
    public var end: PlanPoint
    public var joinedWallId: String?   // end landed on this wall's start or end point
    public var length: Double          // cm
    public var angleDegrees: Double    // 0 = +x, counter-clockwise on screen positive (y down => atan2(-dy, dx))
    public var guides: [SnapGuide]
}

public enum PlanSnapping {
    /// Grid step for the zoom: the smallest of 1, 2, 5, 10, 20, 50, 100 cm that is >= 4 px on screen.
    public static func gridStep(pixelsPerCm: Double) -> Double { gridStepImpl(pixelsPerCm: pixelsPerCm) }

    /// Rounds to gridStep (enabled) else returns value.
    public static func snapLength(_ cm: Double, settings: SnapSettings) -> Double {
        snapLengthImpl(cm, settings: settings)
    }

    /// Nearest multiple of angleStepDegrees, or of a wall angle (mod 90 deg) if closer than half a step.
    public static func snapAngle(_ radians: Double, wallAngles: [Double], settings: SnapSettings) -> Double {
        snapAngleImpl(radians, wallAngles: wallAngles, settings: settings)
    }

    /// Order of rules (first that applies wins for position; guides accumulate):
    /// 1. Door/window: if its proposed center is within (wall thickness / 2 + threshold) of a straight wall's center
    ///    line and its projection falls inside the wall, center goes ON the wall center line, angle = wall angle
    ///    (keep the current facing if it is the opposite one), depth = wall thickness, guide kind .wall.
    /// 2. Other piece: if its back side is within threshold of a wall side face (either face) and roughly parallel
    ///    (or it is the nearest wall face within threshold), rotate parallel with the back against that face and
    ///    move so the back edge touches the face (flush), guide .wall.
    /// 3. Alignment: for each axis, if one of (left edge, center, right edge) of the moving footprint is within
    ///    threshold of the same kind of line of another piece that has the same angle (mod 90 deg), snap and add a
    ///    .alignment guide spanning both pieces. Applied on top of rule 2 along the wall direction.
    /// 4. Otherwise: center rounded with snapLength on x and y.
    public static func snapPiece(_ moving: PieceFootprint, proposedCenter: PlanPoint, walls: [WallGeometryInput],
                                 others: [PieceFootprint], settings: SnapSettings) -> PieceSnap {
        snapPieceImpl(moving, proposedCenter: proposedCenter, walls: walls, others: others, settings: settings)
    }

    /// Wall tool: from `start` to the mouse. 1. If within threshold of an existing wall's start/end point, snap to it
    /// (joinedWallId). 2. Else angle snapped to 15 deg steps (or parallel/perpendicular to `walls`) and length to
    /// snapLength. Guides: .length (label "<length> cm") and .angle (label "<angle> deg").
    public static func snapWallEnd(start: PlanPoint, proposedEnd: PlanPoint, walls: [WallGeometryInput],
                                   settings: SnapSettings) -> WallEndSnap {
        snapWallEndImpl(start: start, proposedEnd: proposedEnd, walls: walls, settings: settings)
    }

    /// Free point (room corners, dimension ends): wall start/end points or wall outline corners within threshold,
    /// else snapLength on x and y.
    public static func snapPoint(_ p: PlanPoint, walls: [WallGeometryInput], settings: SnapSettings) -> PlanPoint {
        snapPointImpl(p, walls: walls, settings: settings)
    }
}
