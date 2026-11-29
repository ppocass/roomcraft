import Foundation

// Pure plan/mesh geometry, centimeters. 3D = (planX, elevation, planY), Y up, like Sweet Home 3D.
// Reference implementation: Sweet Home 3D 7.5 sources (com/eteks/sweethome3d/model/Wall.java, Room.java),
// golden values produced by scripts/sh3d-oracle.sh in Tests/RoomcraftCoreTests/Fixtures/geometry/.

public struct WallGeometryInput: Equatable, Sendable {
    public var id: String
    public var start: PlanPoint
    public var end: PlanPoint
    public var thickness: Double
    public var arcExtent: Double?
    public var wallAtStart: String?
    public var wallAtEnd: String?
    public init(id: String, start: PlanPoint, end: PlanPoint, thickness: Double, arcExtent: Double? = nil,
                wallAtStart: String? = nil, wallAtEnd: String? = nil) {
        self.id = id; self.start = start; self.end = end; self.thickness = thickness
        self.arcExtent = arcExtent; self.wallAtStart = wallAtStart; self.wallAtEnd = wallAtEnd
    }
}

public enum WallGeometry {
    /// Port of Wall.getPoints(): outline of each wall, left side from start to end then right side from end to start,
    /// with the miter joins SH3D computes against wallAtStart / wallAtEnd (a join only counts if the other wall
    /// points back at this one), arcs approximated exactly like SH3D. Keyed by wall id.
    public static func outlines(_ walls: [WallGeometryInput]) -> [String: [PlanPoint]] {
        outlinesImpl(walls)
    }
}

public enum Polygon2D {
    /// Shoelace formula; positive when the points turn clockwise on screen (y down), i.e. counter-clockwise in math axes.
    public static func signedArea(_ points: [PlanPoint]) -> Double { signedAreaImpl(points) }
    public static func area(_ points: [PlanPoint]) -> Double { abs(signedArea(points)) }
    public static func contains(_ points: [PlanPoint], _ p: PlanPoint) -> Bool { containsImpl(points, p) }
    /// Ear clipping. Either winding, collinear and duplicate consecutive points tolerated.
    /// Returns triangle indices into `points` (count multiple of 3), every triangle with the polygon's winding.
    /// Simple (non self-intersecting) polygons only; returns [] for < 3 distinct points or zero area.
    public static func triangulate(_ points: [PlanPoint]) -> [Int] { triangulateImpl(points) }
}

/// Indexed triangle mesh, counter-clockwise front faces seen from outside, one normal per position.
public struct TriMesh: Equatable, Sendable {
    public var positions: [Vec3]
    public var normals: [Vec3]
    public var indices: [UInt32]
    public init(positions: [Vec3] = [], normals: [Vec3] = [], indices: [UInt32] = []) {
        self.positions = positions; self.normals = normals; self.indices = indices
    }
    public var triangleCount: Int { indices.count / 3 }
    /// Appends `other`, offsetting its indices.
    public mutating func append(_ other: TriMesh) { appendImpl(other) }
    /// One group named `groupName`, positions + normals, faces v//vn.
    public func toObj(groupName: String, material: String? = nil) -> ObjMesh { toObjImpl(groupName: groupName, material: material) }
}

public enum MeshBuilder {
    /// Vertical prism over a closed outline: bottom at `bottom`, top at `top` (cm). Side faces get flat normals
    /// (vertices duplicated per side face), plus top and bottom caps (triangulated outline). Closed and watertight
    /// in position space.
    public static func prism(outline: [PlanPoint], bottom: Double, top: Double) -> TriMesh {
        prismImpl(outline: outline, bottom: bottom, top: top)
    }

    /// Horizontal polygon at `elevation`, normal +Y if `facingUp`, else -Y (ceiling).
    public static func floor(points: [PlanPoint], elevation: Double, facingUp: Bool = true) -> TriMesh {
        floorImpl(points: points, elevation: elevation, facingUp: facingUp)
    }

    /// Plan outline of a baseboard along one side of a wall outline (from WallGeometry.outlines):
    /// the side polyline (left = first half of the outline, right = second half reversed) offset outward
    /// by `thickness`, closed into a polygon. Straight walls: 4 points.
    public static func baseboardOutline(wallOutline: [PlanPoint], side: BaseboardSide, thickness: Double) -> [PlanPoint] {
        baseboardOutlineImpl(wallOutline: wallOutline, side: side, thickness: thickness)
    }
}
