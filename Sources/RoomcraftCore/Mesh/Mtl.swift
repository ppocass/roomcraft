import Foundation

extension MtlLibrary {
    private static func parseVec3(_ tokens: [Substring], keyword: String, line: Int) throws -> Vec3 {
        guard tokens.count >= 4 else {
            throw ObjError.malformed(line: line, message: "'\(keyword)' requires 3 numbers")
        }
        let x = try parseObjDouble(tokens[1], line: line)
        let y = try parseObjDouble(tokens[2], line: line)
        let z = try parseObjDouble(tokens[3], line: line)
        return Vec3(x: x, y: y, z: z)
    }

    internal static func parseImpl(_ text: String) throws -> [MtlMaterial] {
        var materials: [MtlMaterial] = []
        var current: MtlMaterial? = nil

        for (lineNum, content) in preprocessObjLines(text) {
            let tokens = content.split(whereSeparator: { $0.isWhitespace })
            guard let keyword = tokens.first else { continue }

            if keyword == "newmtl" {
                if let existing = current {
                    materials.append(existing)
                }
                guard tokens.count >= 2 else {
                    throw ObjError.malformed(line: lineNum, message: "'newmtl' requires a material name")
                }
                let name = tokens[1...].joined(separator: " ")
                current = MtlMaterial(name: name)
                continue
            }

            guard var mat = current else {
                // Lines before the first newmtl are ignored.
                continue
            }

            switch keyword {
            case "Ka":
                mat.ambient = try parseVec3(tokens, keyword: "Ka", line: lineNum)
            case "Kd":
                mat.diffuse = try parseVec3(tokens, keyword: "Kd", line: lineNum)
            case "Ks":
                mat.specular = try parseVec3(tokens, keyword: "Ks", line: lineNum)
            case "Ns":
                guard tokens.count >= 2 else {
                    throw ObjError.malformed(line: lineNum, message: "'Ns' requires a number")
                }
                mat.shininess = try parseObjDouble(tokens[1], line: lineNum)
            case "d":
                guard tokens.count >= 2 else {
                    throw ObjError.malformed(line: lineNum, message: "'d' requires a number")
                }
                mat.opacity = try parseObjDouble(tokens[1], line: lineNum)
            case "Tr":
                guard tokens.count >= 2 else {
                    throw ObjError.malformed(line: lineNum, message: "'Tr' requires a number")
                }
                mat.opacity = 1.0 - (try parseObjDouble(tokens[1], line: lineNum))
            case "illum":
                guard tokens.count >= 2, let val = Int(String(tokens[1])) else {
                    throw ObjError.malformed(line: lineNum, message: "Invalid 'illum' value")
                }
                mat.illum = val
            case "map_Kd":
                guard tokens.count >= 2, let last = tokens.last else {
                    throw ObjError.malformed(line: lineNum, message: "'map_Kd' requires a filename")
                }
                mat.diffuseMap = String(last)
            default:
                mat.extraLines.append(content)
            }

            current = mat
        }

        if let existing = current {
            materials.append(existing)
        }
        return materials
    }

    internal static func serializeImpl(_ materials: [MtlMaterial]) -> String {
        let blocks: [String] = materials.map { mat in
            var lines: [String] = ["newmtl \(mat.name)"]
            if let ka = mat.ambient {
                lines.append("Ka \(formatObjNumber(ka.x)) \(formatObjNumber(ka.y)) \(formatObjNumber(ka.z))")
            }
            if let kd = mat.diffuse {
                lines.append("Kd \(formatObjNumber(kd.x)) \(formatObjNumber(kd.y)) \(formatObjNumber(kd.z))")
            }
            if let ks = mat.specular {
                lines.append("Ks \(formatObjNumber(ks.x)) \(formatObjNumber(ks.y)) \(formatObjNumber(ks.z))")
            }
            if let ns = mat.shininess {
                lines.append("Ns \(formatObjNumber(ns))")
            }
            if let d = mat.opacity {
                lines.append("d \(formatObjNumber(d))")
            }
            if let illum = mat.illum {
                lines.append("illum \(illum)")
            }
            if let mapKd = mat.diffuseMap {
                lines.append("map_Kd \(mapKd)")
            }
            lines.append(contentsOf: mat.extraLines)
            return lines.joined(separator: "\n")
        }

        return blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    }
}
