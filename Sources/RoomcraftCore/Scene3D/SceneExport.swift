import Foundation

extension SceneExport {
    private struct MaterialKey: Hashable {
        var name: String
        var rgb: UInt32
        var textureEntry: String?
        var opacityBits: UInt64
    }

    internal static func objImpl(_ parts: [ScenePart], mtlFileName: String) -> (obj: String, mtl: String) {
        var nonEmptyParts: [(part: ScenePart, groupName: String, materialName: String)] = []
        nonEmptyParts.reserveCapacity(parts.count)

        var groupCounters: [String: Int] = [:]
        var materialNameByKey: [MaterialKey: String] = [:]
        var usedMaterialNames = Set<String>()
        var orderedMaterials: [(name: String, material: SceneMaterial)] = []

        for part in parts {
            guard part.mesh.triangleCount > 0, !part.mesh.positions.isEmpty else { continue }

            let cleanId = part.elementId.replacingOccurrences(of: " ", with: "_")
            let counterKey = "\(part.kind.rawValue)_\(cleanId)"
            let index = groupCounters[counterKey, default: 0]
            groupCounters[counterKey] = index + 1
            let groupName = "\(counterKey)_\(index)"

            let rgb = part.material.color & 0xFFFFFF
            let key = MaterialKey(
                name: part.material.name,
                rgb: rgb,
                textureEntry: part.material.textureEntry,
                opacityBits: part.material.opacity.bitPattern
            )

            let matName: String
            if let existing = materialNameByKey[key] {
                matName = existing
            } else {
                var base = part.material.name
                    .split(whereSeparator: { $0.isWhitespace })
                    .joined(separator: "_")
                if base.isEmpty {
                    base = "material"
                }
                var candidate = base
                var suffix = 2
                while usedMaterialNames.contains(candidate) {
                    candidate = "\(base)_\(suffix)"
                    suffix += 1
                }
                usedMaterialNames.insert(candidate)
                materialNameByKey[key] = candidate
                orderedMaterials.append((candidate, part.material))
                matName = candidate
            }

            nonEmptyParts.append((part, groupName, matName))
        }

        // Build MTL
        var mtlBytes: [UInt8] = []
        mtlBytes.reserveCapacity(orderedMaterials.count * 64)
        for (i, entry) in orderedMaterials.enumerated() {
            if i > 0 { mtlBytes.append(10) }
            let rgb = entry.material.color & 0xFFFFFF
            let r = Double((rgb >> 16) & 0xFF) / 255.0
            let g = Double((rgb >> 8) & 0xFF) / 255.0
            let b = Double(rgb & 0xFF) / 255.0
            mtlBytes.append(contentsOf: "newmtl ".utf8)
            mtlBytes.append(contentsOf: entry.name.utf8)
            mtlBytes.append(contentsOf: "\nKd ".utf8)
            appendObjNumber(r, to: &mtlBytes)
            mtlBytes.append(32)
            appendObjNumber(g, to: &mtlBytes)
            mtlBytes.append(32)
            appendObjNumber(b, to: &mtlBytes)
            mtlBytes.append(contentsOf: "\nd ".utf8)
            appendObjNumber(entry.material.opacity, to: &mtlBytes)
            mtlBytes.append(10)
        }

        let totalVerts = nonEmptyParts.reduce(0) { $0 + $1.part.mesh.positions.count }
        let totalTris = nonEmptyParts.reduce(0) { $0 + $1.part.mesh.triangleCount }
        var objBytes: [UInt8] = []
        objBytes.reserveCapacity(totalVerts * 56 + totalTris * 24 + nonEmptyParts.count * 48)

        objBytes.append(contentsOf: "mtllib ".utf8)
        objBytes.append(contentsOf: mtlFileName.utf8)
        objBytes.append(10)

        for item in nonEmptyParts {
            for p in item.part.mesh.positions {
                objBytes.append(118) // 'v'
                objBytes.append(32)
                appendObjNumber(p.x, to: &objBytes)
                objBytes.append(32)
                appendObjNumber(p.y, to: &objBytes)
                objBytes.append(32)
                appendObjNumber(p.z, to: &objBytes)
                objBytes.append(10)
            }
        }

        for item in nonEmptyParts {
            let p = item.part
            if p.uvs.count == p.mesh.positions.count {
                for uv in p.uvs {
                    objBytes.append(118) // 'v'
                    objBytes.append(116) // 't'
                    objBytes.append(32)
                    appendObjNumber(uv.u, to: &objBytes)
                    objBytes.append(32)
                    appendObjNumber(uv.v, to: &objBytes)
                    objBytes.append(10)
                }
            }
        }

        for item in nonEmptyParts {
            let mesh = item.part.mesh
            if mesh.normals.count == mesh.positions.count {
                for n in mesh.normals {
                    objBytes.append(118) // 'v'
                    objBytes.append(110) // 'n'
                    objBytes.append(32)
                    appendObjNumber(n.x, to: &objBytes)
                    objBytes.append(32)
                    appendObjNumber(n.y, to: &objBytes)
                    objBytes.append(32)
                    appendObjNumber(n.z, to: &objBytes)
                    objBytes.append(10)
                }
            }
        }

        var vOffset = 1
        var vtOffset = 1
        var vnOffset = 1

        for item in nonEmptyParts {
            let mesh = item.part.mesh
            let hasUV = item.part.uvs.count == mesh.positions.count
            let hasNorm = mesh.normals.count == mesh.positions.count

            objBytes.append(103) // 'g'
            objBytes.append(32)
            objBytes.append(contentsOf: item.groupName.utf8)
            objBytes.append(contentsOf: "\nusemtl ".utf8)
            objBytes.append(contentsOf: item.materialName.utf8)
            objBytes.append(10)

            let indices = mesh.indices
            let limit = indices.count - (indices.count % 3)
            var t = 0
            while t < limit {
                let i0 = Int(indices[t])
                let i1 = Int(indices[t + 1])
                let i2 = Int(indices[t + 2])
                objBytes.append(102) // 'f'
                objBytes.append(32)
                appendFaceCorner(i0, vOffset: vOffset, vtOffset: vtOffset, vnOffset: vnOffset, hasUV: hasUV, hasNorm: hasNorm, to: &objBytes)
                objBytes.append(32)
                appendFaceCorner(i1, vOffset: vOffset, vtOffset: vtOffset, vnOffset: vnOffset, hasUV: hasUV, hasNorm: hasNorm, to: &objBytes)
                objBytes.append(32)
                appendFaceCorner(i2, vOffset: vOffset, vtOffset: vtOffset, vnOffset: vnOffset, hasUV: hasUV, hasNorm: hasNorm, to: &objBytes)
                objBytes.append(10)
                t += 3
            }

            vOffset += mesh.positions.count
            if hasUV { vtOffset += item.part.uvs.count }
            if hasNorm { vnOffset += mesh.normals.count }
        }

        return (
            obj: String(decoding: objBytes, as: UTF8.self),
            mtl: String(decoding: mtlBytes, as: UTF8.self)
        )
    }

    @inline(__always)
    private static func appendInt(_ value: Int, to out: inout [UInt8]) {
        if value == 0 {
            out.append(48)
            return
        }
        var v = value
        if v < 0 {
            out.append(45)
            v = -v
        }
        var buf: (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                  UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8) =
            (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
        var len = 0
        withUnsafeMutableBytes(of: &buf) { ptr in
            let p = ptr.bindMemory(to: UInt8.self)
            while v > 0 {
                p[len] = UInt8(48 + (v % 10))
                v /= 10
                len += 1
            }
            var i = len - 1
            while i >= 0 {
                out.append(p[i])
                i -= 1
            }
        }
    }

    @inline(__always)
    private static func appendFaceCorner(
        _ idx: Int,
        vOffset: Int,
        vtOffset: Int,
        vnOffset: Int,
        hasUV: Bool,
        hasNorm: Bool,
        to out: inout [UInt8]
    ) {
        appendInt(vOffset + idx, to: &out)
        if hasUV && hasNorm {
            out.append(47) // '/'
            appendInt(vtOffset + idx, to: &out)
            out.append(47)
            appendInt(vnOffset + idx, to: &out)
        } else if hasUV {
            out.append(47)
            appendInt(vtOffset + idx, to: &out)
        } else if hasNorm {
            out.append(47)
            out.append(47)
            appendInt(vnOffset + idx, to: &out)
        }
    }

    @inline(__always)
    private static func appendObjNumber(_ value: Double, to out: inout [UInt8]) {
        guard value.isFinite, abs(value) < 1_000_000_000.0 else {
            out.append(contentsOf: formatObjNumber(value).utf8)
            return
        }
        let scaled = Int64((value * 1_000_000.0).rounded())
        if scaled == 0 {
            out.append(48)
            return
        }
        if scaled < 0 {
            out.append(45) // '-'
        }
        let absScaled = scaled < 0 ? -scaled : scaled
        let intPart = Int(absScaled / 1_000_000)
        let fracPart = Int(absScaled % 1_000_000)
        appendInt(intPart, to: &out)
        if fracPart == 0 {
            return
        }
        out.append(46) // '.'
        let d0 = UInt8(48 + (fracPart / 100_000) % 10)
        let d1 = UInt8(48 + (fracPart / 10_000) % 10)
        let d2 = UInt8(48 + (fracPart / 1_000) % 10)
        let d3 = UInt8(48 + (fracPart / 100) % 10)
        let d4 = UInt8(48 + (fracPart / 10) % 10)
        let d5 = UInt8(48 + fracPart % 10)
        if d5 != 48 {
            out.append(d0); out.append(d1); out.append(d2); out.append(d3); out.append(d4); out.append(d5)
        } else if d4 != 48 {
            out.append(d0); out.append(d1); out.append(d2); out.append(d3); out.append(d4)
        } else if d3 != 48 {
            out.append(d0); out.append(d1); out.append(d2); out.append(d3)
        } else if d2 != 48 {
            out.append(d0); out.append(d1); out.append(d2)
        } else if d1 != 48 {
            out.append(d0); out.append(d1)
        } else {
            out.append(d0)
        }
    }
}
