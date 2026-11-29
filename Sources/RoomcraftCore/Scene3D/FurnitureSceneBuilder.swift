import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

internal enum FurnitureSceneBuilder {
    private struct CachedModel {
        var mesh: ObjMesh
        var materials: [String: MtlMaterial]
        var baseDir: String
    }

    private struct VertexKey: Hashable {
        var pos: Int
        var tex: Int
        var norm: Int
    }

    static func buildFurniture(
        document: Sh3dDocument,
        pieces: [HomePiece],
        levelsById: [String: HomeLevel],
        options: SceneBuildOptions
    ) -> [ScenePart] {
        guard options.includeFurniture, !pieces.isEmpty else { return [] }

        var modelRotations: [String: [Double]] = [:]
        collectModelRotations(in: document.home.root, into: &modelRotations)

        var cache: [String: CachedModel?] = [:]
        var parts: [ScenePart] = []

        for piece in pieces {
            if let filterLevel = options.levelId, piece.level != filterLevel {
                continue
            }
            guard piece.visible || options.includeInvisible else {
                continue
            }

            let baseElevation = piece.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            let rot = modelRotations[piece.id]

            if let modelPath = piece.model, let loaded = loadModel(path: modelPath, archive: document.archive, cache: &cache) {
                let pieceParts = buildPieceFromObj(
                    piece: piece,
                    model: loaded,
                    archive: document.archive,
                    baseElevation: baseElevation,
                    modelRotation: rot
                )
                if !pieceParts.isEmpty {
                    parts.append(contentsOf: pieceParts)
                    continue
                }
            }

            if let boxPart = buildFallbackBox(piece: piece, baseElevation: baseElevation) {
                parts.append(boxPart)
            }
        }

        return parts
    }

    private static func collectModelRotations(in element: XElement, into map: inout [String: [Double]]) {
        for child in element.childElements {
            switch child.name {
            case "furnitureGroup":
                collectModelRotations(in: child, into: &map)
            case "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit":
                if let id = child.attribute("id"),
                   !id.isEmpty,
                   let raw = child.attribute("modelRotation") {
                    let nums = raw.split(whereSeparator: { $0.isWhitespace }).compactMap { Double($0) }
                    if nums.count == 9 && nums.allSatisfy({ $0.isFinite }) {
                        map[id] = nums
                    }
                }
            default:
                break
            }
        }
    }

    private static func loadModel(
        path: String,
        archive: Sh3dArchive,
        cache: inout [String: CachedModel?]
    ) -> CachedModel? {
        if let cached = cache[path] {
            return cached
        }

        guard let data = archive[path],
              !data.isEmpty,
              !data.contains(0),
              let parsedObj = parseObjFast(data),
              !parsedObj.positions.isEmpty,
              !parsedObj.groups.isEmpty else {
            cache[path] = nil
            return nil
        }

        let baseDir: String
        if let slash = path.lastIndex(of: "/") {
            baseDir = String(path[...slash])
        } else {
            baseDir = ""
        }

        var materials: [String: MtlMaterial] = [:]
        for lib in parsedObj.materialLibraries {
            let cleanLib = normalizeRelativePath(lib)
            let candidates = [baseDir + cleanLib, cleanLib]
            for candidate in candidates {
                if let mtlData = archive[candidate],
                   !mtlData.isEmpty,
                   !mtlData.contains(0),
                   let mtlText = decodeText(mtlData),
                   let parsedMtls = try? MtlLibrary.parse(mtlText) {
                    for mat in parsedMtls {
                        materials[mat.name] = mat
                    }
                    break
                }
            }
        }

        let loaded = CachedModel(mesh: parsedObj, materials: materials, baseDir: baseDir)
        cache[path] = loaded
        return loaded
    }

    private static func decodeText(_ data: Data) -> String? {
        String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
    }

    private static func normalizeRelativePath(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "\\", with: "/")
        while s.hasPrefix("./") {
            s.removeFirst(2)
        }
        return s
    }

    private static func buildPieceFromObj(
        piece: HomePiece,
        model: CachedModel,
        archive: Sh3dArchive,
        baseElevation: Double,
        modelRotation: [Double]?
    ) -> [ScenePart] {
        let obj = model.mesh
        let m = modelRotation ?? [1, 0, 0, 0, 1, 0, 0, 0, 1]

        // Apply modelRotation (3x3 row-major)
        var rotatedPositions = [Vec3]()
        rotatedPositions.reserveCapacity(obj.positions.count)

        var minX = Double.infinity, minY = Double.infinity, minZ = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity, maxZ = -Double.infinity

        for p in obj.positions {
            let rx = m[0] * p.x + m[1] * p.y + m[2] * p.z
            let ry = m[3] * p.x + m[4] * p.y + m[5] * p.z
            let rz = m[6] * p.x + m[7] * p.y + m[8] * p.z
            rotatedPositions.append(Vec3(x: rx, y: ry, z: rz))
            if rx < minX { minX = rx }
            if ry < minY { minY = ry }
            if rz < minZ { minZ = rz }
            if rx > maxX { maxX = rx }
            if ry > maxY { maxY = ry }
            if rz > maxZ { maxZ = rz }
        }

        guard minX.isFinite else { return [] }

        let cx = 0.5 * (minX + maxX)
        let cz = 0.5 * (minZ + maxZ)
        let sizeX = maxX - minX
        let sizeY = maxY - minY
        let sizeZ = maxZ - minZ

        let sx = sizeX > 1e-9 ? piece.width / sizeX : 1.0
        let sy = sizeY > 1e-9 ? piece.height / sizeY : 1.0
        let sz = sizeZ > 1e-9 ? piece.depth / sizeZ : 1.0

        let mirrorX = piece.modelMirrored ? -1.0 : 1.0
        let rawCosA = cos(piece.angle)
        let rawSinA = sin(piece.angle)
        let cosA: Double
        let sinA: Double
        if abs(rawCosA) < 5e-7 {
            cosA = 0.0
            sinA = rawSinA >= 0 ? 1.0 : -1.0
        } else if abs(rawSinA) < 5e-7 {
            sinA = 0.0
            cosA = rawCosA >= 0 ? 1.0 : -1.0
        } else {
            cosA = rawCosA
            sinA = rawSinA
        }
        let posYOffset = baseElevation + piece.elevation

        var worldPositions = [Vec3]()
        worldPositions.reserveCapacity(rotatedPositions.count)
        for rp in rotatedPositions {
            let lx = (rp.x - cx) * sx * mirrorX
            let ly = (rp.y - minY) * sy
            let lz = (rp.z - cz) * sz
            let wx = piece.x + lx * cosA - lz * sinA
            let wy = posYOffset + ly
            let wz = piece.y + lx * sinA + lz * cosA
            worldPositions.append(Vec3(x: wx, y: wy, z: wz))
        }

        // Cofactor matrix of m for normals (M^-T up to positive scale if multiplied by sign(det))
        let c00 = m[4] * m[8] - m[5] * m[7]
        let c01 = m[5] * m[6] - m[3] * m[8]
        let c02 = m[3] * m[7] - m[4] * m[6]
        let c10 = m[2] * m[7] - m[1] * m[8]
        let c11 = m[0] * m[8] - m[2] * m[6]
        let c12 = m[1] * m[6] - m[0] * m[7]
        let c20 = m[1] * m[5] - m[2] * m[4]
        let c21 = m[2] * m[3] - m[0] * m[5]
        let c22 = m[0] * m[4] - m[1] * m[3]
        let detM = m[0] * c00 + m[1] * c01 + m[2] * c02
        let detSign = detM < 0 ? -1.0 : 1.0
        let flipWinding = (detM < 0) != piece.modelMirrored

        let invSx = abs(sx) > 1e-9 ? 1.0 / sx : 1.0
        let invSy = abs(sy) > 1e-9 ? 1.0 / sy : 1.0
        let invSz = abs(sz) > 1e-9 ? 1.0 / sz : 1.0

        var worldNormals = [Vec3]()
        worldNormals.reserveCapacity(obj.normals.count)
        for n in obj.normals {
            let rnx = (c00 * n.x + c01 * n.y + c02 * n.z) * detSign
            let rny = (c10 * n.x + c11 * n.y + c12 * n.z) * detSign
            let rnz = (c20 * n.x + c21 * n.y + c22 * n.z) * detSign

            let lnx = rnx * invSx * mirrorX
            let lny = rny * invSy
            let lnz = rnz * invSz

            let wnx = lnx * cosA - lnz * sinA
            let wnz = lnx * sinA + lnz * cosA
            let len = sqrt(wnx * wnx + lny * lny + wnz * wnz)
            if len > 1e-12 {
                worldNormals.append(Vec3(x: wnx / len, y: lny / len, z: wnz / len))
            } else {
                worldNormals.append(Vec3(x: 0.0, y: 1.0, z: 0.0))
            }
        }

        var parts: [ScenePart] = []
        parts.reserveCapacity(obj.groups.count)

        for group in obj.groups {
            var mesh = TriMesh()
            var uvs: [UV] = []
            let hasAnyUV = !obj.texcoords.isEmpty && group.faces.contains { face in
                face.vertices.contains { $0.texcoord != nil }
            }

            var vertexMap: [VertexKey: UInt32] = [:]

            for face in group.faces {
                guard face.vertices.count >= 3 else { continue }
                let v0 = face.vertices[0]
                for i in 1..<(face.vertices.count - 1) {
                    let va = v0
                    let vb = flipWinding ? face.vertices[i + 1] : face.vertices[i]
                    let vc = flipWinding ? face.vertices[i] : face.vertices[i + 1]

                    if let nA = va.normal, let nB = vb.normal, let nC = vc.normal,
                       nA < worldNormals.count, nB < worldNormals.count, nC < worldNormals.count {
                        let refs = [(va, nA), (vb, nB), (vc, nC)]
                        for (ref, nIdx) in refs {
                            let key = VertexKey(pos: ref.position, tex: ref.texcoord ?? -1, norm: nIdx)
                            if let existing = vertexMap[key] {
                                mesh.indices.append(existing)
                            } else {
                                let idx = UInt32(mesh.positions.count)
                                vertexMap[key] = idx
                                mesh.positions.append(worldPositions[ref.position])
                                mesh.normals.append(worldNormals[nIdx])
                                if hasAnyUV {
                                    if let tIdx = ref.texcoord, tIdx < obj.texcoords.count {
                                        uvs.append(obj.texcoords[tIdx])
                                    } else {
                                        uvs.append(UV(u: 0.0, v: 0.0))
                                    }
                                }
                                mesh.indices.append(idx)
                            }
                        }
                    } else {
                        let p0 = worldPositions[va.position]
                        let p1 = worldPositions[vb.position]
                        let p2 = worldPositions[vc.position]
                        let faceNormal = triangleNormal(p0, p1, p2)
                        let base = UInt32(mesh.positions.count)
                        mesh.positions.append(contentsOf: [p0, p1, p2])
                        mesh.normals.append(contentsOf: [faceNormal, faceNormal, faceNormal])
                        if hasAnyUV {
                            for ref in [va, vb, vc] {
                                if let tIdx = ref.texcoord, tIdx < obj.texcoords.count {
                                    uvs.append(obj.texcoords[tIdx])
                                } else {
                                    uvs.append(UV(u: 0.0, v: 0.0))
                                }
                            }
                        }
                        mesh.indices.append(contentsOf: [base, base + 1, base + 2])
                    }
                }
            }

            guard mesh.triangleCount > 0 else { continue }

            let mtl = group.material.flatMap { model.materials[$0] }
            let color: UInt32
            if let overrideColor = piece.color {
                color = overrideColor & 0xFFFFFF
            } else if let kd = mtl?.diffuse {
                color = rgbToUInt32(kd)
            } else {
                color = 0xCCCCCC
            }

            let opacity = mtl?.opacity ?? 1.0
            let textureEntry: String?
            if piece.color == nil, let mapKd = mtl?.diffuseMap {
                let cleanMap = normalizeRelativePath(mapKd)
                if archive[model.baseDir + cleanMap] != nil {
                    textureEntry = model.baseDir + cleanMap
                } else if archive[cleanMap] != nil {
                    textureEntry = cleanMap
                } else {
                    textureEntry = mapKd
                }
            } else {
                textureEntry = nil
            }

            let matName: String
            if piece.color != nil {
                matName = WallSceneBuilder.materialName("piece", color)
            } else if let mName = group.material, !mName.isEmpty {
                matName = mName
            } else {
                matName = WallSceneBuilder.materialName("furniture", color)
            }

            parts.append(ScenePart(
                elementId: piece.id,
                kind: .furniture,
                level: piece.level,
                material: SceneMaterial(
                    name: matName,
                    color: color,
                    textureEntry: textureEntry,
                    opacity: opacity
                ),
                mesh: mesh,
                uvs: hasAnyUV ? uvs : []
            ))
        }

        return parts
    }

    private static func buildFallbackBox(piece: HomePiece, baseElevation: Double) -> ScenePart? {
        guard piece.width > 0, piece.depth > 0, piece.height > 0 else { return nil }
        let ca = cos(piece.angle)
        let sa = sin(piece.angle)
        let hw = piece.width * 0.5
        let hd = piece.depth * 0.5
        let outline = [
            PlanPoint(piece.x - hw * ca + hd * sa, piece.y - hw * sa - hd * ca),
            PlanPoint(piece.x + hw * ca + hd * sa, piece.y + hw * sa - hd * ca),
            PlanPoint(piece.x + hw * ca - hd * sa, piece.y + hw * sa + hd * ca),
            PlanPoint(piece.x - hw * ca - hd * sa, piece.y - hw * sa + hd * ca),
        ]
        let yBot = baseElevation + piece.elevation
        let yTop = yBot + piece.height
        let mesh = MeshBuilder.prism(outline: outline, bottom: yBot, top: yTop)
        guard mesh.triangleCount > 0 else { return nil }
        let color = (piece.color.map { $0 & 0xFFFFFF }) ?? 0xCCCCCC
        return ScenePart(
            elementId: piece.id,
            kind: .furniture,
            level: piece.level,
            material: SceneMaterial(name: WallSceneBuilder.materialName("box", color), color: color),
            mesh: mesh,
            uvs: []
        )
    }

    private static func triangleNormal(_ p0: Vec3, _ p1: Vec3, _ p2: Vec3) -> Vec3 {
        let e1x = p1.x - p0.x, e1y = p1.y - p0.y, e1z = p1.z - p0.z
        let e2x = p2.x - p0.x, e2y = p2.y - p0.y, e2z = p2.z - p0.z
        let cx = e1y * e2z - e1z * e2y
        let cy = e1z * e2x - e1x * e2z
        let cz = e1x * e2y - e1y * e2x
        let len = sqrt(cx * cx + cy * cy + cz * cz)
        if len > 1e-12 {
            return Vec3(x: cx / len, y: cy / len, z: cz / len)
        }
        return Vec3(x: 0.0, y: 1.0, z: 0.0)
    }

    private static func rgbToUInt32(_ rgb: Vec3) -> UInt32 {
        let r = UInt32(max(0.0, min(255.0, (rgb.x * 255.0).rounded())))
        let g = UInt32(max(0.0, min(255.0, (rgb.y * 255.0).rounded())))
        let b = UInt32(max(0.0, min(255.0, (rgb.z * 255.0).rounded())))
        return (r << 16) | (g << 8) | b
    }

    // MARK: - Fast UTF-8 OBJ Parser

    private static func parseObjFast(_ data: Data) -> ObjMesh? {
        // Handle line continuations only if '\' before newline exists
        if data.contains(92) { // '\\'
            guard let text = decodeText(data) else { return nil }
            return try? ObjMesh.parse(text)
        }

        return data.withUnsafeBytes { rawBuf -> ObjMesh? in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return nil }
            let count = rawBuf.count

            var positions: [Vec3] = []
            var texcoords: [UV] = []
            var normals: [Vec3] = []
            var materialLibraries: [String] = []
            var groups: [ObjGroup] = []

            var currentMaterial: String? = nil
            var currentGroup = ObjGroup(name: "default", material: nil, faces: [])

            @inline(__always)
            func isSpace(_ b: UInt8) -> Bool {
                b == 32 || b == 9 || b == 13
            }

            @inline(__always)
            func parseFastDouble(_ start: Int, _ end: Int) -> Double? {
                let len = end - start
                guard len > 0 else { return nil }
                if len < 63 {
                    var buf: (CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar,
                              CChar, CChar, CChar, CChar, CChar, CChar, CChar, CChar) =
                        (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,
                         0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
                    return withUnsafeMutableBytes(of: &buf) { ptr -> Double? in
                        let cPtr = ptr.bindMemory(to: CChar.self).baseAddress!
                        for k in 0..<len {
                            cPtr[k] = CChar(bitPattern: base[start + k])
                        }
                        cPtr[len] = 0
                        var endPtr: UnsafeMutablePointer<CChar>? = nil
                        let val = strtod(cPtr, &endPtr)
                        guard endPtr == cPtr.advanced(by: len), val.isFinite else { return nil }
                        return val
                    }
                }
                let s = String(decoding: UnsafeBufferPointer(start: base.advanced(by: start), count: len), as: UTF8.self)
                return Double(s)
            }

            @inline(__always)
            func parseFastInt(_ start: Int, _ end: Int) -> Int? {
                guard start < end else { return nil }
                var idx = start
                var sign = 1
                if base[idx] == 45 { // '-'
                    sign = -1
                    idx += 1
                } else if base[idx] == 43 { // '+'
                    idx += 1
                }
                guard idx < end else { return nil }
                var val = 0
                while idx < end {
                    let b = base[idx]
                    guard b >= 48 && b <= 57 else { return nil }
                    let digit = Int(b - 48)
                    if val > (Int.max - digit) / 10 { return nil }
                    val = val * 10 + digit
                    idx += 1
                }
                return sign * val
            }

            @inline(__always)
            func resolveIdx(_ raw: Int, _ total: Int) -> Int? {
                guard raw != 0 else { return nil }
                let r = raw > 0 ? raw - 1 : total + raw
                return (r >= 0 && r < total) ? r : nil
            }

            var pos = 0
            while pos < count {
                // Find end of line
                var lineEnd = pos
                while lineEnd < count && base[lineEnd] != 10 {
                    lineEnd += 1
                }
                defer { pos = lineEnd + 1 }

                // Trim leading spaces
                var s = pos
                while s < lineEnd && isSpace(base[s]) { s += 1 }
                if s >= lineEnd || base[s] == 35 { continue } // empty or '#'

                // Trim trailing spaces
                var e = lineEnd
                while e > s && isSpace(base[e - 1]) { e -= 1 }
                guard s < e else { continue }

                // First token [s, kwEnd)
                var kwEnd = s
                while kwEnd < e && !isSpace(base[kwEnd]) { kwEnd += 1 }
                let kwLen = kwEnd - s

                @inline(__always)
                func nextToken(_ cur: inout Int) -> (Int, Int)? {
                    while cur < e && isSpace(base[cur]) { cur += 1 }
                    guard cur < e else { return nil }
                    let t0 = cur
                    while cur < e && !isSpace(base[cur]) { cur += 1 }
                    return (t0, cur)
                }

                var cursor = kwEnd
                if kwLen == 1 && base[s] == 118 { // 'v'
                    guard let t1 = nextToken(&cursor),
                          let t2 = nextToken(&cursor),
                          let t3 = nextToken(&cursor),
                          let x = parseFastDouble(t1.0, t1.1),
                          let y = parseFastDouble(t2.0, t2.1),
                          let z = parseFastDouble(t3.0, t3.1) else {
                        return nil
                    }
                    positions.append(Vec3(x: x, y: y, z: z))
                } else if kwLen == 2 && base[s] == 118 && base[s + 1] == 116 { // 'vt'
                    guard let t1 = nextToken(&cursor),
                          let t2 = nextToken(&cursor),
                          let u = parseFastDouble(t1.0, t1.1),
                          let v = parseFastDouble(t2.0, t2.1) else {
                        return nil
                    }
                    texcoords.append(UV(u: u, v: v))
                } else if kwLen == 2 && base[s] == 118 && base[s + 1] == 110 { // 'vn'
                    guard let t1 = nextToken(&cursor),
                          let t2 = nextToken(&cursor),
                          let t3 = nextToken(&cursor),
                          let x = parseFastDouble(t1.0, t1.1),
                          let y = parseFastDouble(t2.0, t2.1),
                          let z = parseFastDouble(t3.0, t3.1) else {
                        return nil
                    }
                    normals.append(Vec3(x: x, y: y, z: z))
                } else if kwLen == 1 && base[s] == 102 { // 'f'
                    var refs: [ObjVertexRef] = []
                    refs.reserveCapacity(4)
                    while let tok = nextToken(&cursor) {
                        var slash1: Int? = nil
                        var slash2: Int? = nil
                        var k = tok.0
                        while k < tok.1 {
                            if base[k] == 47 {
                                if slash1 == nil { slash1 = k }
                                else if slash2 == nil { slash2 = k }
                                else { return nil }
                            }
                            k += 1
                        }
                        let pEnd = slash1 ?? tok.1
                        guard let rawP = parseFastInt(tok.0, pEnd),
                              let pIdx = resolveIdx(rawP, positions.count) else {
                            return nil
                        }
                        var tIdx: Int? = nil
                        if let s1 = slash1 {
                            let tStart = s1 + 1
                            let tEnd = slash2 ?? tok.1
                            if tStart < tEnd {
                                guard let rawT = parseFastInt(tStart, tEnd),
                                      let resolvedT = resolveIdx(rawT, texcoords.count) else {
                                    return nil
                                }
                                tIdx = resolvedT
                            }
                        }
                        var nIdx: Int? = nil
                        if let s2 = slash2 {
                            let nStart = s2 + 1
                            if nStart < tok.1 {
                                guard let rawN = parseFastInt(nStart, tok.1),
                                      let resolvedN = resolveIdx(rawN, normals.count) else {
                                    return nil
                                }
                                nIdx = resolvedN
                            }
                        }
                        refs.append(ObjVertexRef(position: pIdx, texcoord: tIdx, normal: nIdx))
                    }
                    guard refs.count >= 3 else { return nil }
                    currentGroup.faces.append(ObjFace(vertices: refs))
                } else if kwLen == 1 && (base[s] == 103 || base[s] == 111) { // 'g' or 'o'
                    groups.append(currentGroup)
                    while cursor < e && isSpace(base[cursor]) { cursor += 1 }
                    let name = cursor < e
                        ? String(decoding: UnsafeBufferPointer(start: base.advanced(by: cursor), count: e - cursor), as: UTF8.self)
                        : "default"
                    currentGroup = ObjGroup(name: name, material: currentMaterial, faces: [])
                } else if kwLen == 6 && base[s] == 117 && base[s + 1] == 115 && base[s + 2] == 101 && base[s + 3] == 109 && base[s + 4] == 116 && base[s + 5] == 108 { // 'usemtl'
                    while cursor < e && isSpace(base[cursor]) { cursor += 1 }
                    let mat = cursor < e
                        ? String(decoding: UnsafeBufferPointer(start: base.advanced(by: cursor), count: e - cursor), as: UTF8.self)
                        : nil
                    currentMaterial = mat
                    if !currentGroup.faces.isEmpty {
                        groups.append(currentGroup)
                        currentGroup = ObjGroup(name: currentGroup.name, material: currentMaterial, faces: [])
                    } else {
                        currentGroup.material = currentMaterial
                    }
                } else if kwLen == 6 && base[s] == 109 && base[s + 1] == 116 && base[s + 2] == 108 && base[s + 3] == 108 && base[s + 4] == 105 && base[s + 5] == 98 { // 'mtllib'
                    while cursor < e && isSpace(base[cursor]) { cursor += 1 }
                    if cursor < e {
                        let lib = String(decoding: UnsafeBufferPointer(start: base.advanced(by: cursor), count: e - cursor), as: UTF8.self)
                        materialLibraries.append(lib)
                    }
                }
            }

            groups.append(currentGroup)
            let nonEmpty = groups.filter { !$0.faces.isEmpty }
            return ObjMesh(
                positions: positions,
                texcoords: texcoords,
                normals: normals,
                groups: nonEmpty,
                materialLibraries: materialLibraries
            )
        }
    }
}
