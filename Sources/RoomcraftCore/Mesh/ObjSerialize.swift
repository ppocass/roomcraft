import Foundation

internal func formatObjNumber(_ value: Double) -> String {
    var s = String(format: "%.6f", value)
    if s.contains(".") {
        while s.last == "0" {
            s.removeLast()
        }
        if s.last == "." {
            s.removeLast()
        }
    }
    if s == "-0" {
        return "0"
    }
    return s
}

extension ObjMesh {
    internal func serializeImpl() -> String {
        var lines: [String] = []

        for lib in materialLibraries {
            lines.append("mtllib \(lib)")
        }
        for p in positions {
            lines.append("v \(formatObjNumber(p.x)) \(formatObjNumber(p.y)) \(formatObjNumber(p.z))")
        }
        for uv in texcoords {
            lines.append("vt \(formatObjNumber(uv.u)) \(formatObjNumber(uv.v))")
        }
        for n in normals {
            lines.append("vn \(formatObjNumber(n.x)) \(formatObjNumber(n.y)) \(formatObjNumber(n.z))")
        }

        for group in groups {
            lines.append("g \(group.name)")
            if let material = group.material {
                lines.append("usemtl \(material)")
            }
            for face in group.faces {
                let vertexTokens = face.vertices.map { ref -> String in
                    let p = ref.position + 1
                    switch (ref.texcoord, ref.normal) {
                    case (nil, nil):
                        return "\(p)"
                    case (let t?, nil):
                        return "\(p)/\(t + 1)"
                    case (nil, let n?):
                        return "\(p)//\(n + 1)"
                    case (let t?, let n?):
                        return "\(p)/\(t + 1)/\(n + 1)"
                    }
                }
                lines.append("f " + vertexTokens.joined(separator: " "))
            }
        }

        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    internal func boundingBoxImpl() -> (min: Vec3, max: Vec3)? {
        guard let first = positions.first else { return nil }
        var minX = first.x, minY = first.y, minZ = first.z
        var maxX = first.x, maxY = first.y, maxZ = first.z
        for p in positions.dropFirst() {
            if p.x < minX { minX = p.x }
            if p.y < minY { minY = p.y }
            if p.z < minZ { minZ = p.z }
            if p.x > maxX { maxX = p.x }
            if p.y > maxY { maxY = p.y }
            if p.z > maxZ { maxZ = p.z }
        }
        return (min: Vec3(x: minX, y: minY, z: minZ), max: Vec3(x: maxX, y: maxY, z: maxZ))
    }

    internal func triangulatedImpl() -> ObjMesh {
        let newGroups = groups.map { group in
            var newFaces: [ObjFace] = []
            for face in group.faces {
                if face.vertices.count <= 3 {
                    newFaces.append(face)
                } else {
                    let v0 = face.vertices[0]
                    for i in 1..<(face.vertices.count - 1) {
                        newFaces.append(ObjFace(vertices: [v0, face.vertices[i], face.vertices[i + 1]]))
                    }
                }
            }
            return ObjGroup(name: group.name, material: group.material, faces: newFaces)
        }
        return ObjMesh(
            positions: positions,
            texcoords: texcoords,
            normals: normals,
            groups: newGroups,
            materialLibraries: materialLibraries
        )
    }
}
