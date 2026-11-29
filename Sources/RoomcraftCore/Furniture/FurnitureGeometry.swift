import Foundation

extension FurnitureRecipe {
    func validateParts(checkColors: Bool) throws {
        guard !parts.isEmpty else {
            throw FurnitureError.empty
        }
        var seenIds = Set<String>()
        for part in parts {
            guard seenIds.insert(part.id).inserted else {
                throw FurnitureError.duplicatePartId(part.id)
            }
            switch part.shape {
            case let .box(width, height, depth):
                guard width > 0, height > 0, depth > 0,
                      width.isFinite, height.isFinite, depth.isFinite else {
                    throw FurnitureError.badDimension(partId: part.id)
                }
            case let .cylinder(radius, height, segments):
                guard radius > 0, height > 0, segments >= 3,
                      radius.isFinite, height.isFinite else {
                    throw FurnitureError.badDimension(partId: part.id)
                }
            }
            if checkColors {
                _ = try parseHexColor(part.material.color, partId: part.id)
            }
        }
    }

    func computeBounds() throws -> (min: Vec3, max: Vec3) {
        try validateParts(checkColors: false)
        var minV = Vec3(x: .infinity, y: .infinity, z: .infinity)
        var maxV = Vec3(x: -.infinity, y: -.infinity, z: -.infinity)

        for part in parts {
            for v in partVertices(part) {
                if v.x < minV.x { minV.x = v.x }
                if v.y < minV.y { minV.y = v.y }
                if v.z < minV.z { minV.z = v.z }
                if v.x > maxV.x { maxV.x = v.x }
                if v.y > maxV.y { maxV.y = v.y }
                if v.z > maxV.z { maxV.z = v.z }
            }
        }
        return (min: minV, max: maxV)
    }

    func bakeModel(mtlFileName: String) throws -> (obj: String, mtl: String) {
        try validateParts(checkColors: true)
        let box = try computeBounds()
        let offset = box.min

        var positions: [Vec3] = []
        var normals: [Vec3] = []
        var groups: [ObjGroup] = []
        var materials: [MtlMaterial] = []

        for part in parts {
            let color = try parseHexColor(part.material.color, partId: part.id)
            let matName = "m_\(part.id)"
            materials.append(MtlMaterial(
                name: matName,
                diffuse: color,
                shininess: 20,
                opacity: 1
            ))

            let (partPositions, triangles) = buildPartMesh(part, offset: offset)
            let basePosIndex = positions.count
            positions.append(contentsOf: partPositions)

            var faces: [ObjFace] = []
            faces.reserveCapacity(triangles.count)

            for (i0, i1, i2) in triangles {
                let p0 = partPositions[i0]
                let p1 = partPositions[i1]
                let p2 = partPositions[i2]
                let normal = faceNormal(p0, p1, p2)
                let normalIdx = normals.count
                normals.append(normal)

                faces.append(ObjFace(vertices: [
                    ObjVertexRef(position: basePosIndex + i0, normal: normalIdx),
                    ObjVertexRef(position: basePosIndex + i1, normal: normalIdx),
                    ObjVertexRef(position: basePosIndex + i2, normal: normalIdx)
                ]))
            }

            groups.append(ObjGroup(name: part.id, material: matName, faces: faces))
        }

        let mesh = ObjMesh(
            positions: positions,
            normals: normals,
            groups: groups,
            materialLibraries: [mtlFileName]
        )
        return (obj: mesh.serialize(), mtl: MtlLibrary.serialize(materials))
    }
}

private func parseHexColor(_ hex: String, partId: String) throws -> Vec3 {
    guard hex.count == 7, hex.first == "#" else {
        throw FurnitureError.badColor(partId: partId)
    }
    let hexDigits = hex.dropFirst()
    guard hexDigits.allSatisfy({ $0.isHexDigit }),
          let value = UInt32(hexDigits, radix: 16) else {
        throw FurnitureError.badColor(partId: partId)
    }
    let r = Double((value >> 16) & 0xFF) / 255.0
    let g = Double((value >> 8) & 0xFF) / 255.0
    let b = Double(value & 0xFF) / 255.0
    return Vec3(x: r, y: g, z: b)
}

private func rotateY(_ v: Vec3, around center: Vec3, degrees: Double) -> Vec3 {
    guard degrees != 0 else { return v }
    let rad = degrees * .pi / 180.0
    let c = cos(rad)
    let s = sin(rad)
    let dx = v.x - center.x
    let dz = v.z - center.z
    return Vec3(
        x: center.x + dx * c + dz * s,
        y: v.y,
        z: center.z - dx * s + dz * c
    )
}

private func partVertices(_ part: FurniturePart) -> [Vec3] {
    let p = part.position
    switch part.shape {
    case let .box(w, h, d):
        let center = Vec3(x: p.x + w * 0.5, y: p.y + h * 0.5, z: p.z + d * 0.5)
        let raw = [
            Vec3(x: p.x,     y: p.y,     z: p.z),
            Vec3(x: p.x + w, y: p.y,     z: p.z),
            Vec3(x: p.x + w, y: p.y + h, z: p.z),
            Vec3(x: p.x,     y: p.y + h, z: p.z),
            Vec3(x: p.x,     y: p.y,     z: p.z + d),
            Vec3(x: p.x + w, y: p.y,     z: p.z + d),
            Vec3(x: p.x + w, y: p.y + h, z: p.z + d),
            Vec3(x: p.x,     y: p.y + h, z: p.z + d)
        ]
        return raw.map { rotateY($0, around: center, degrees: part.rotationY) }

    case let .cylinder(r, h, segments):
        let center = Vec3(x: p.x, y: p.y + h * 0.5, z: p.z)
        var verts: [Vec3] = []
        verts.reserveCapacity(segments * 2)
        for i in 0..<segments {
            let theta = 2.0 * .pi * Double(i) / Double(segments)
            let x = p.x + r * cos(theta)
            let z = p.z + r * sin(theta)
            verts.append(rotateY(Vec3(x: x, y: p.y, z: z), around: center, degrees: part.rotationY))
            verts.append(rotateY(Vec3(x: x, y: p.y + h, z: z), around: center, degrees: part.rotationY))
        }
        return verts
    }
}

private func buildPartMesh(_ part: FurniturePart, offset: Vec3) -> ([Vec3], [(Int, Int, Int)]) {
    let p = part.position
    switch part.shape {
    case let .box(w, h, d):
        let center = Vec3(x: p.x + w * 0.5, y: p.y + h * 0.5, z: p.z + d * 0.5)
        let raw = [
            Vec3(x: p.x,     y: p.y,     z: p.z),     // 0: 000
            Vec3(x: p.x + w, y: p.y,     z: p.z),     // 1: 100
            Vec3(x: p.x + w, y: p.y + h, z: p.z),     // 2: 110
            Vec3(x: p.x,     y: p.y + h, z: p.z),     // 3: 010
            Vec3(x: p.x,     y: p.y,     z: p.z + d), // 4: 001
            Vec3(x: p.x + w, y: p.y,     z: p.z + d), // 5: 101
            Vec3(x: p.x + w, y: p.y + h, z: p.z + d), // 6: 111
            Vec3(x: p.x,     y: p.y + h, z: p.z + d)  // 7: 011
        ]
        let verts = raw.map { v -> Vec3 in
            let r = rotateY(v, around: center, degrees: part.rotationY)
            return Vec3(x: r.x - offset.x, y: r.y - offset.y, z: r.z - offset.z)
        }
        let tris: [(Int, Int, Int)] = [
            // Front (+Z)
            (4, 5, 6), (4, 6, 7),
            // Back (-Z)
            (1, 0, 3), (1, 3, 2),
            // Right (+X)
            (5, 1, 2), (5, 2, 6),
            // Left (-X)
            (0, 4, 7), (0, 7, 3),
            // Top (+Y)
            (7, 6, 2), (7, 2, 3),
            // Bottom (-Y)
            (0, 1, 5), (0, 5, 4)
        ]
        return (verts, tris)

    case let .cylinder(r, h, segments):
        let center = Vec3(x: p.x, y: p.y + h * 0.5, z: p.z)
        var verts: [Vec3] = []
        verts.reserveCapacity(segments * 2 + 2)

        for i in 0..<segments {
            let theta = 2.0 * .pi * Double(i) / Double(segments)
            let x = p.x + r * cos(theta)
            let z = p.z + r * sin(theta)
            let b = rotateY(Vec3(x: x, y: p.y, z: z), around: center, degrees: part.rotationY)
            verts.append(Vec3(x: b.x - offset.x, y: b.y - offset.y, z: b.z - offset.z))
        }
        for i in 0..<segments {
            let theta = 2.0 * .pi * Double(i) / Double(segments)
            let x = p.x + r * cos(theta)
            let z = p.z + r * sin(theta)
            let t = rotateY(Vec3(x: x, y: p.y + h, z: z), around: center, degrees: part.rotationY)
            verts.append(Vec3(x: t.x - offset.x, y: t.y - offset.y, z: t.z - offset.z))
        }
        let bottomCenterIdx = verts.count
        verts.append(Vec3(x: p.x - offset.x, y: p.y - offset.y, z: p.z - offset.z))
        let topCenterIdx = verts.count
        verts.append(Vec3(x: p.x - offset.x, y: p.y + h - offset.y, z: p.z - offset.z))

        var tris: [(Int, Int, Int)] = []
        tris.reserveCapacity(segments * 4)
        for i in 0..<segments {
            let next = (i + 1) % segments
            let b0 = i
            let b1 = next
            let t0 = segments + i
            let t1 = segments + next
            // Side
            tris.append((b0, t0, t1))
            tris.append((b0, t1, b1))
            // Top disc (+Y)
            tris.append((topCenterIdx, t1, t0))
            // Bottom disc (-Y)
            tris.append((bottomCenterIdx, b0, b1))
        }
        return (verts, tris)
    }
}

private func faceNormal(_ a: Vec3, _ b: Vec3, _ c: Vec3) -> Vec3 {
    let ux = b.x - a.x, uy = b.y - a.y, uz = b.z - a.z
    let vx = c.x - a.x, vy = c.y - a.y, vz = c.z - a.z
    let nx = uy * vz - uz * vy
    let ny = uz * vx - ux * vz
    let nz = ux * vy - uy * vx
    let len = sqrt(nx * nx + ny * ny + nz * nz)
    guard len > 0 else { return Vec3(x: 0, y: 1, z: 0) }
    return Vec3(x: nx / len, y: ny / len, z: nz / len)
}
