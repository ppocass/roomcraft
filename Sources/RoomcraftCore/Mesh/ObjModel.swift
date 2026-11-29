import Foundation

public struct UV: Equatable, Sendable {
    public var u: Double
    public var v: Double
    public init(u: Double, v: Double) { self.u = u; self.v = v }
}

/// Indices are 0-based and already resolved (negative OBJ indices converted).
public struct ObjVertexRef: Equatable, Sendable {
    public var position: Int
    public var texcoord: Int?
    public var normal: Int?
    public init(position: Int, texcoord: Int? = nil, normal: Int? = nil) {
        self.position = position
        self.texcoord = texcoord
        self.normal = normal
    }
}

/// Polygon as written in the file (not triangulated).
public struct ObjFace: Equatable, Sendable {
    public var vertices: [ObjVertexRef]
    public init(vertices: [ObjVertexRef]) { self.vertices = vertices }
}

/// Run of faces sharing a group name and a material.
/// Faces before any g/o line go to a group named "default".
/// `g name` or `o name` starts a new group; `usemtl` inside a group that already has faces
/// starts a new ObjGroup with the same name and the new material.
/// The current material carries over to the next g/o group until another usemtl.
public struct ObjGroup: Equatable, Sendable {
    public var name: String
    public var material: String?
    public var faces: [ObjFace]
    public init(name: String, material: String? = nil, faces: [ObjFace] = []) {
        self.name = name
        self.material = material
        self.faces = faces
    }
}

public enum ObjError: Error, Equatable {
    case malformed(line: Int, message: String)   // bad number, index out of range, face with < 3 vertices
}

public struct ObjMesh: Equatable, Sendable {
    public var positions: [Vec3]
    public var texcoords: [UV]
    public var normals: [Vec3]
    public var groups: [ObjGroup]          // groups with zero faces are dropped
    public var materialLibraries: [String] // from mtllib lines, in order

    public init(positions: [Vec3] = [], texcoords: [UV] = [], normals: [Vec3] = [], groups: [ObjGroup] = [], materialLibraries: [String] = []) {
        self.positions = positions
        self.texcoords = texcoords
        self.normals = normals
        self.groups = groups
        self.materialLibraries = materialLibraries
    }

    /// Handles v (extra w ignored), vt (extra w ignored), vn, f in forms 1 / 1/2 / 1//3 / 1/2/3, negative indices,
    /// g, o, usemtl, mtllib, comments (#), blank lines, CRLF, lines ending with "\" continued on next line.
    /// Ignores s, l, p and unknown statements.
    public static func parse(_ text: String) throws -> ObjMesh {
        fatalError("TODO: ObjMesh.parse")
    }

    /// Writes mtllib lines, v, vt, vn, then per group "g name", "usemtl m" (if any), faces (1-based).
    /// Numbers with up to 6 decimals, no trailing zeros ("1", "0.5", "-0.333333").
    /// Contract: parse(serialize()) == self (within the 6-decimal rounding).
    public func serialize() -> String {
        fatalError("TODO: ObjMesh.serialize")
    }

    /// nil when there are no positions.
    public func boundingBox() -> (min: Vec3, max: Vec3)? {
        fatalError("TODO: ObjMesh.boundingBox")
    }

    /// Fan triangulation of every polygon (v0, vi, vi+1). Same positions/texcoords/normals arrays.
    public func triangulated() -> ObjMesh {
        fatalError("TODO: ObjMesh.triangulated")
    }
}

public struct MtlMaterial: Equatable, Sendable {
    public var name: String
    public var ambient: Vec3?       // Ka
    public var diffuse: Vec3?       // Kd
    public var specular: Vec3?      // Ks
    public var shininess: Double?   // Ns
    public var opacity: Double?     // d, or 1 - Tr
    public var illum: Int?
    public var diffuseMap: String?  // last token of map_Kd (options like -s 1 1 1 skipped)
    public var extraLines: [String] // other statements of this material, trimmed, in order

    public init(name: String, ambient: Vec3? = nil, diffuse: Vec3? = nil, specular: Vec3? = nil, shininess: Double? = nil,
                opacity: Double? = nil, illum: Int? = nil, diffuseMap: String? = nil, extraLines: [String] = []) {
        self.name = name
        self.ambient = ambient
        self.diffuse = diffuse
        self.specular = specular
        self.shininess = shininess
        self.opacity = opacity
        self.illum = illum
        self.diffuseMap = diffuseMap
        self.extraLines = extraLines
    }
}

public enum MtlLibrary {
    public static func parse(_ text: String) throws -> [MtlMaterial] {
        fatalError("TODO: MtlLibrary.parse")
    }

    /// Writes "newmtl", then Ka Kd Ks Ns d illum map_Kd (only those set), then extraLines; blank line between materials.
    /// Contract: parse(serialize(m)) == m.
    public static func serialize(_ materials: [MtlMaterial]) -> String {
        fatalError("TODO: MtlLibrary.serialize")
    }
}
