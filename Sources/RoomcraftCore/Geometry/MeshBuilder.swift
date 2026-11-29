import Foundation

extension TriMesh {
    internal mutating func appendImpl(_ other: TriMesh) {
        let offset = UInt32(positions.count)
        positions.append(contentsOf: other.positions)
        normals.append(contentsOf: other.normals)
        indices.append(contentsOf: other.indices.map { $0 + offset })
    }

    internal func toObjImpl(groupName: String, material: String?) -> ObjMesh {
        var faces: [ObjFace] = []
        let triCount = triangleCount
        faces.reserveCapacity(triCount)

        for t in 0..<triCount {
            let i0 = Int(indices[3 * t])
            let i1 = Int(indices[3 * t + 1])
            let i2 = Int(indices[3 * t + 2])
            let v0 = ObjVertexRef(position: i0, normal: i0 < normals.count ? i0 : nil)
            let v1 = ObjVertexRef(position: i1, normal: i1 < normals.count ? i1 : nil)
            let v2 = ObjVertexRef(position: i2, normal: i2 < normals.count ? i2 : nil)
            faces.append(ObjFace(vertices: [v0, v1, v2]))
        }

        let groups = faces.isEmpty ? [] : [ObjGroup(name: groupName, material: material, faces: faces)]
        return ObjMesh(positions: positions, texcoords: [], normals: normals, groups: groups, materialLibraries: [])
    }
}

extension MeshBuilder {
    internal static func prismImpl(outline: [PlanPoint], bottom: Double, top: Double) -> TriMesh {
        let ringIndices = Polygon2D.cleanedRing(outline)
        guard ringIndices.count >= 3, top != bottom else { return TriMesh() }

        let lo = min(bottom, top)
        let hi = max(bottom, top)
        let pts = ringIndices.map { outline[$0] }
        let sa = Polygon2D.signedArea(pts)
        guard abs(sa) > 1e-9 else { return TriMesh() }

        var mesh = TriMesh()
        mesh.append(floorImpl(points: pts, elevation: hi, facingUp: true))
        mesh.append(floorImpl(points: pts, elevation: lo, facingUp: false))

        let windingSign = sa > 0 ? 1.0 : -1.0
        for i in 0..<pts.count {
            let p0 = pts[i]
            let p1 = pts[(i + 1) % pts.count]
            let dx = p1.x - p0.x
            let dz = p1.y - p0.y
            let len = hypot(dx, dz)
            guard len > 0 else { continue }

            let n = Vec3(x: windingSign * dz / len, y: 0.0, z: -windingSign * dx / len)
            let base = UInt32(mesh.positions.count)
            mesh.positions.append(Vec3(x: p0.x, y: lo, z: p0.y))
            mesh.positions.append(Vec3(x: p1.x, y: lo, z: p1.y))
            mesh.positions.append(Vec3(x: p1.x, y: hi, z: p1.y))
            mesh.positions.append(Vec3(x: p0.x, y: hi, z: p0.y))
            mesh.normals.append(contentsOf: [n, n, n, n])

            if sa > 0 {
                mesh.indices.append(contentsOf: [
                    base + 0, base + 3, base + 2,
                    base + 0, base + 2, base + 1,
                ])
            } else {
                mesh.indices.append(contentsOf: [
                    base + 0, base + 2, base + 3,
                    base + 0, base + 1, base + 2,
                ])
            }
        }

        return mesh
    }

    internal static func floorImpl(points: [PlanPoint], elevation: Double, facingUp: Bool) -> TriMesh {
        let tris = Polygon2D.triangulate(points)
        guard !tris.isEmpty else { return TriMesh() }

        let sa = Polygon2D.signedArea(points)
        let shouldFlip = (facingUp && sa > 0) || (!facingUp && sa < 0)
        let normal = Vec3(x: 0.0, y: facingUp ? 1.0 : -1.0, z: 0.0)

        let positions = points.map { Vec3(x: $0.x, y: elevation, z: $0.y) }
        let normals = Array(repeating: normal, count: points.count)

        var indices: [UInt32] = []
        indices.reserveCapacity(tris.count)
        for t in stride(from: 0, to: tris.count, by: 3) {
            let i0 = UInt32(tris[t])
            let i1 = UInt32(tris[t + 1])
            let i2 = UInt32(tris[t + 2])
            if shouldFlip {
                indices.append(contentsOf: [i0, i2, i1])
            } else {
                indices.append(contentsOf: [i0, i1, i2])
            }
        }

        return TriMesh(positions: positions, normals: normals, indices: indices)
    }

    internal static func baseboardOutlineImpl(wallOutline: [PlanPoint], side: BaseboardSide, thickness: Double) -> [PlanPoint] {
        guard wallOutline.count >= 4, wallOutline.count % 2 == 0, thickness > 0 else { return [] }
        let half = wallOutline.count / 2
        let sidePts: [PlanPoint]
        let normalSign: Double
        switch side {
        case .left:
            sidePts = Array(wallOutline[0..<half])
            normalSign = 1.0
        case .right:
            sidePts = Array(wallOutline[half..<wallOutline.count].reversed())
            normalSign = -1.0
        }

        guard sidePts.count >= 2 else { return [] }

        var segNormals: [(x: Double, y: Double)] = []
        segNormals.reserveCapacity(sidePts.count - 1)
        for i in 0..<(sidePts.count - 1) {
            let dx = sidePts[i + 1].x - sidePts[i].x
            let dy = sidePts[i + 1].y - sidePts[i].y
            let len = hypot(dx, dy)
            if len > 1e-12 {
                segNormals.append((normalSign * dy / len, -normalSign * dx / len))
            } else {
                segNormals.append((0.0, 0.0))
            }
        }

        var offsetPts: [PlanPoint] = []
        offsetPts.reserveCapacity(sidePts.count)
        for i in 0..<sidePts.count {
            let p = sidePts[i]
            if i == 0 {
                let n = segNormals[0]
                offsetPts.append(PlanPoint(p.x + thickness * n.x, p.y + thickness * n.y))
            } else if i == sidePts.count - 1 {
                let n = segNormals[segNormals.count - 1]
                offsetPts.append(PlanPoint(p.x + thickness * n.x, p.y + thickness * n.y))
            } else {
                let n0 = segNormals[i - 1]
                let n1 = segNormals[i]
                let mx = n0.x + n1.x
                let my = n0.y + n1.y
                let mLen = hypot(mx, my)
                if mLen > 1e-9 {
                    let ux = mx / mLen
                    let uy = my / mLen
                    let dot = ux * n1.x + uy * n1.y
                    let scale = dot > 0.2 ? min(thickness / dot, 2.0 * thickness) : thickness
                    offsetPts.append(PlanPoint(p.x + scale * ux, p.y + scale * uy))
                } else {
                    offsetPts.append(PlanPoint(p.x + thickness * n1.x, p.y + thickness * n1.y))
                }
            }
        }

        return sidePts + offsetPts.reversed()
    }
}
