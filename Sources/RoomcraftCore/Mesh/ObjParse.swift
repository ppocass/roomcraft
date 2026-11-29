import Foundation

/// Preprocesses OBJ/MTL text: strips `\r`, joins `\`-continued lines with a space,
/// trims whitespace, and drops empty or `#`-comment lines while keeping 1-based source line numbers.
internal func preprocessObjLines(_ text: String) -> [(line: Int, content: String)] {
    let rawLines = text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
        .split(separator: "\n", omittingEmptySubsequences: false)
        .map(String.init)

    var result: [(line: Int, content: String)] = []
    var i = 0
    while i < rawLines.count {
        let startLine = i + 1
        var current = rawLines[i]
        while current.hasSuffix("\\") && i + 1 < rawLines.count {
            current.removeLast()
            i += 1
            current += " " + rawLines[i]
        }
        let trimmed = current.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && !trimmed.hasPrefix("#") {
            result.append((line: startLine, content: trimmed))
        }
        i += 1
    }
    return result
}

internal func parseObjDouble(_ token: Substring, line: Int) throws -> Double {
    guard let value = Double(String(token)) else {
        throw ObjError.malformed(line: line, message: "Invalid number '\(token)'")
    }
    return value
}

private func resolveObjIndex(_ token: Substring, count: Int, line: Int) throws -> Int {
    guard let raw = Int(String(token)), raw != 0 else {
        throw ObjError.malformed(line: line, message: "Invalid index '\(token)'")
    }
    let resolved = raw > 0 ? raw - 1 : count + raw
    guard resolved >= 0 && resolved < count else {
        throw ObjError.malformed(line: line, message: "Index \(raw) out of range (count: \(count))")
    }
    return resolved
}

extension ObjMesh {
    internal static func parseImpl(_ text: String) throws -> ObjMesh {
        var positions: [Vec3] = []
        var texcoords: [UV] = []
        var normals: [Vec3] = []
        var materialLibraries: [String] = []
        var groups: [ObjGroup] = []

        var currentMaterial: String? = nil
        var currentGroup = ObjGroup(name: "default", material: nil, faces: [])

        for (lineNum, content) in preprocessObjLines(text) {
            let tokens = content.split(whereSeparator: { $0.isWhitespace })
            guard let keyword = tokens.first else { continue }

            switch keyword {
            case "v":
                guard tokens.count >= 4 else {
                    throw ObjError.malformed(line: lineNum, message: "Vertex 'v' requires at least 3 coordinates")
                }
                let x = try parseObjDouble(tokens[1], line: lineNum)
                let y = try parseObjDouble(tokens[2], line: lineNum)
                let z = try parseObjDouble(tokens[3], line: lineNum)
                positions.append(Vec3(x: x, y: y, z: z))

            case "vt":
                guard tokens.count >= 3 else {
                    throw ObjError.malformed(line: lineNum, message: "Texcoord 'vt' requires at least 2 coordinates")
                }
                let u = try parseObjDouble(tokens[1], line: lineNum)
                let v = try parseObjDouble(tokens[2], line: lineNum)
                texcoords.append(UV(u: u, v: v))

            case "vn":
                guard tokens.count >= 4 else {
                    throw ObjError.malformed(line: lineNum, message: "Normal 'vn' requires 3 coordinates")
                }
                let x = try parseObjDouble(tokens[1], line: lineNum)
                let y = try parseObjDouble(tokens[2], line: lineNum)
                let z = try parseObjDouble(tokens[3], line: lineNum)
                normals.append(Vec3(x: x, y: y, z: z))

            case "mtllib":
                if tokens.count >= 2 {
                    materialLibraries.append(tokens[1...].joined(separator: " "))
                }

            case "g", "o":
                groups.append(currentGroup)
                let name = tokens.count >= 2 ? tokens[1...].joined(separator: " ") : "default"
                currentGroup = ObjGroup(name: name, material: currentMaterial, faces: [])

            case "usemtl":
                let mat = tokens.count >= 2 ? tokens[1...].joined(separator: " ") : nil
                currentMaterial = mat
                if !currentGroup.faces.isEmpty {
                    groups.append(currentGroup)
                    currentGroup = ObjGroup(name: currentGroup.name, material: currentMaterial, faces: [])
                } else {
                    currentGroup.material = currentMaterial
                }

            case "f":
                guard tokens.count >= 4 else {
                    throw ObjError.malformed(line: lineNum, message: "Face has fewer than 3 vertices")
                }
                var refs: [ObjVertexRef] = []
                refs.reserveCapacity(tokens.count - 1)
                for token in tokens.dropFirst() {
                    let parts = token.split(separator: "/", omittingEmptySubsequences: false)
                    guard parts.count <= 3, !parts[0].isEmpty else {
                        throw ObjError.malformed(line: lineNum, message: "Malformed face vertex '\(token)'")
                    }
                    let pos = try resolveObjIndex(parts[0], count: positions.count, line: lineNum)
                    let tex: Int? = (parts.count >= 2 && !parts[1].isEmpty)
                        ? try resolveObjIndex(parts[1], count: texcoords.count, line: lineNum)
                        : nil
                    let norm: Int? = (parts.count == 3 && !parts[2].isEmpty)
                        ? try resolveObjIndex(parts[2], count: normals.count, line: lineNum)
                        : nil
                    refs.append(ObjVertexRef(position: pos, texcoord: tex, normal: norm))
                }
                currentGroup.faces.append(ObjFace(vertices: refs))

            default:
                break
            }
        }

        groups.append(currentGroup)
        let nonEmptyGroups = groups.filter { !$0.faces.isEmpty }
        return ObjMesh(
            positions: positions,
            texcoords: texcoords,
            normals: normals,
            groups: nonEmptyGroups,
            materialLibraries: materialLibraries
        )
    }
}
