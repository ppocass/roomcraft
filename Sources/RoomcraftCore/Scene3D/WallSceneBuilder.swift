import Foundation

internal enum WallSceneBuilder {
    static func buildWalls(
        walls: [HomeWall],
        pieces: [HomePiece],
        levelsById: [String: HomeLevel],
        defaultWallHeight: Double,
        options: SceneBuildOptions
    ) -> [ScenePart] {
        guard !walls.isEmpty else { return [] }

        let wallInputs = walls.map { w in
            WallGeometryInput(
                id: w.id,
                start: w.start,
                end: w.end,
                thickness: w.thickness,
                arcExtent: w.arcExtent,
                wallAtStart: w.wallAtStart,
                wallAtEnd: w.wallAtEnd
            )
        }
        let outlines = WallGeometry.outlines(wallInputs)

        let openings = pieces.filter { piece in
            piece.kind == .doorOrWindow
                && (piece.visible || options.includeInvisible)
                && piece.width > 0
                && piece.depth > 0
                && piece.height > 0
        }

        var parts: [ScenePart] = []

        for wall in walls {
            if let filterLevel = options.levelId, wall.level != filterLevel {
                continue
            }
            guard let outline = outlines[wall.id], outline.count >= 4 else {
                continue
            }

            let baseElevation = wall.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            let hStart = wall.height ?? defaultWallHeight
            let hEnd = wall.heightAtEnd ?? hStart
            guard max(hStart, hEnd) > 1e-6 else { continue }

            let isArc = wall.arcExtent.map { abs($0) > 1e-9 } ?? false
            let wallParts: (left: TriMesh, right: TriMesh, top: TriMesh, ends: TriMesh)
            if isArc || outline.count != 4 {
                wallParts = buildWholeWall(
                    outline: outline,
                    baseElevation: baseElevation,
                    hStart: hStart,
                    hEnd: hEnd
                )
            } else {
                wallParts = buildStraightWallWithOpenings(
                    wall: wall,
                    outline: outline,
                    baseElevation: baseElevation,
                    hStart: hStart,
                    hEnd: hEnd,
                    openings: openings
                )
            }

            let leftColor = (wall.leftSideColor.map { $0 & 0xFFFFFF }) ?? 0xFFFFFF
            let rightColor = (wall.rightSideColor.map { $0 & 0xFFFFFF }) ?? 0xFFFFFF

            if wallParts.left.triangleCount > 0 {
                parts.append(ScenePart(
                    elementId: wall.id,
                    kind: .wallLeft,
                    level: wall.level,
                    material: SceneMaterial(name: materialName("wall_left", leftColor), color: leftColor),
                    mesh: wallParts.left,
                    uvs: []
                ))
            }
            if wallParts.right.triangleCount > 0 {
                parts.append(ScenePart(
                    elementId: wall.id,
                    kind: .wallRight,
                    level: wall.level,
                    material: SceneMaterial(name: materialName("wall_right", rightColor), color: rightColor),
                    mesh: wallParts.right,
                    uvs: []
                ))
            }
            if wallParts.top.triangleCount > 0 {
                parts.append(ScenePart(
                    elementId: wall.id,
                    kind: .wallTop,
                    level: wall.level,
                    material: SceneMaterial(name: materialName("wall_top", 0xFFFFFF), color: 0xFFFFFF),
                    mesh: wallParts.top,
                    uvs: []
                ))
            }
            if wallParts.ends.triangleCount > 0 {
                parts.append(ScenePart(
                    elementId: wall.id,
                    kind: .wallEnds,
                    level: wall.level,
                    material: SceneMaterial(name: materialName("wall_ends", 0xFFFFFF), color: 0xFFFFFF),
                    mesh: wallParts.ends,
                    uvs: []
                ))
            }
        }

        return parts
    }

    static func buildBaseboards(
        walls: [HomeWall],
        pieces: [HomePiece],
        levelsById: [String: HomeLevel],
        options: SceneBuildOptions
    ) -> [ScenePart] {
        guard !walls.isEmpty else { return [] }

        let wallInputs = walls.map { w in
            WallGeometryInput(
                id: w.id,
                start: w.start,
                end: w.end,
                thickness: w.thickness,
                arcExtent: w.arcExtent,
                wallAtStart: w.wallAtStart,
                wallAtEnd: w.wallAtEnd
            )
        }
        let outlines = WallGeometry.outlines(wallInputs)

        let openings = pieces.filter { piece in
            piece.kind == .doorOrWindow
                && (piece.visible || options.includeInvisible)
                && piece.width > 0
                && piece.depth > 0
                && piece.height > 0
        }

        var parts: [ScenePart] = []

        for wall in walls {
            if let filterLevel = options.levelId, wall.level != filterLevel {
                continue
            }
            guard let outline = outlines[wall.id], outline.count >= 4 else {
                continue
            }
            let baseElevation = wall.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            let isArc = wall.arcExtent.map { abs($0) > 1e-9 } ?? false

            let sides: [(side: BaseboardSide, bb: HomeBaseboard?, wallColor: UInt32?)] = [
                (.left, wall.leftBaseboard, wall.leftSideColor),
                (.right, wall.rightBaseboard, wall.rightSideColor),
            ]

            for (side, maybeBB, wallColor) in sides {
                guard let bb = maybeBB, bb.thickness > 0, bb.height > 0 else { continue }
                let bbOutline = MeshBuilder.baseboardOutline(wallOutline: outline, side: side, thickness: bb.thickness)
                guard bbOutline.count >= 4 else { continue }

                var mesh = TriMesh()
                if isArc || outline.count != 4 || bbOutline.count != 4 {
                    mesh = MeshBuilder.prism(outline: bbOutline, bottom: baseElevation, top: baseElevation + bb.height)
                } else {
                    let matchingOpenings = matchingWallOpenings(
                        wall: wall,
                        outline: outline,
                        openings: openings
                    ).filter { $0.elevation < bb.height - 1e-4 && ($0.elevation + $0.height) > 1e-4 }

                    if matchingOpenings.isEmpty {
                        mesh = MeshBuilder.prism(outline: bbOutline, bottom: baseElevation, top: baseElevation + bb.height)
                    } else {
                        mesh = buildCutBaseboard(
                            wall: wall,
                            bbOutline: bbOutline,
                            baseElevation: baseElevation,
                            bbHeight: bb.height,
                            openings: matchingOpenings
                        )
                    }
                }

                guard mesh.triangleCount > 0 else { continue }
                let color = (bb.color.map { $0 & 0xFFFFFF })
                    ?? (wallColor.map { $0 & 0xFFFFFF })
                    ?? 0xFFFFFF
                parts.append(ScenePart(
                    elementId: wall.id,
                    kind: .baseboard,
                    level: wall.level,
                    material: SceneMaterial(name: materialName("baseboard", color), color: color),
                    mesh: mesh,
                    uvs: []
                ))
            }
        }

        return parts
    }

    // MARK: - Straight Walls & Openings

    private struct WallOpening {
        var s0: Double
        var s1: Double
        var elevation: Double
        var height: Double
    }

    private struct HeightBand: Equatable {
        var bot: Double
        var top: Double? // nil = wall top (may be sloped)
    }

    private struct Station {
        var left: PlanPoint
        var right: PlanPoint
        var sValue: Double? // nil for start/end mitered boundaries
        var topYLeft: Double
        var topYRight: Double
    }

    private static func matchingWallOpenings(
        wall: HomeWall,
        outline: [PlanPoint],
        openings: [HomePiece]
    ) -> [WallOpening] {
        let dx = wall.end.x - wall.start.x
        let dy = wall.end.y - wall.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return [] }

        let ux = dx / length
        let uy = dy / length
        let wallAngle = atan2(dy, dx)
        let maxAngleDiff = 5.0 * .pi / 180.0 + 1e-9

        var matched: [WallOpening] = []
        for piece in openings {
            guard piece.level == wall.level else { continue }

            let dAngle = piece.angle - wallAngle
            let angleDiff = atan2(abs(sin(dAngle)), abs(cos(dAngle)))
            guard angleDiff <= maxAngleDiff else { continue }

            let footprint = pieceFootprint(piece)
            guard convexPolygonsIntersect(outline, footprint) else { continue }

            var sMin = Double.infinity
            var sMax = -Double.infinity
            for pt in footprint {
                let s = (pt.x - wall.start.x) * ux + (pt.y - wall.start.y) * uy
                if s < sMin { sMin = s }
                if s > sMax { sMax = s }
            }
            if sMax > sMin + 1e-4 {
                matched.append(WallOpening(
                    s0: sMin,
                    s1: sMax,
                    elevation: max(0.0, piece.elevation),
                    height: piece.height
                ))
            }
        }
        return matched
    }

    private static func buildStraightWallWithOpenings(
        wall: HomeWall,
        outline: [PlanPoint],
        baseElevation: Double,
        hStart: Double,
        hEnd: Double,
        openings: [HomePiece]
    ) -> (left: TriMesh, right: TriMesh, top: TriMesh, ends: TriMesh) {
        let dx = wall.end.x - wall.start.x
        let dy = wall.end.y - wall.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else {
            return (TriMesh(), TriMesh(), TriMesh(), TriMesh())
        }

        let matched = matchingWallOpenings(wall: wall, outline: outline, openings: openings)
        if matched.isEmpty {
            return buildWholeWall(outline: outline, baseElevation: baseElevation, hStart: hStart, hEnd: hEnd)
        }

        let ux = dx / length
        let uy = dy / length
        let L0 = outline[0]
        let L1 = outline[1]
        let R1 = outline[2]
        let R0 = outline[3]

        let sL0 = (L0.x - wall.start.x) * ux + (L0.y - wall.start.y) * uy
        let sL1 = (L1.x - wall.start.x) * ux + (L1.y - wall.start.y) * uy
        let sR0 = (R0.x - wall.start.x) * ux + (R0.y - wall.start.y) * uy
        let sR1 = (R1.x - wall.start.x) * ux + (R1.y - wall.start.y) * uy

        let sBodyMin = max(sL0, sR0)
        let sBodyMax = min(sL1, sR1)
        guard sBodyMax > sBodyMin + 1e-3, abs(sL1 - sL0) > 1e-6, abs(sR1 - sR0) > 1e-6 else {
            return buildWholeWall(outline: outline, baseElevation: baseElevation, hStart: hStart, hEnd: hEnd)
        }

        func topElevation(at point: PlanPoint) -> Double {
            if abs(hEnd - hStart) <= 1e-9 {
                return baseElevation + hStart
            }
            let t = ((point.x - wall.start.x) * ux + (point.y - wall.start.y) * uy) / length
            return baseElevation + hStart + (hEnd - hStart) * t
        }

        var cutCoords: [Double] = []
        var activeOpenings: [(s0: Double, s1: Double, elev: Double, height: Double)] = []
        for op in matched {
            if op.s1 <= sBodyMin + 1e-3 || op.s0 >= sBodyMax - 1e-3 {
                continue
            }
            let clamped0 = op.s0 <= sBodyMin + 1e-3 ? sBodyMin : op.s0
            let clamped1 = op.s1 >= sBodyMax - 1e-3 ? sBodyMax : op.s1
            if clamped1 > clamped0 + 1e-3 {
                activeOpenings.append((clamped0, clamped1, op.elevation, op.height))
                if clamped0 > sBodyMin + 1e-3 { cutCoords.append(clamped0) }
                if clamped1 < sBodyMax - 1e-3 { cutCoords.append(clamped1) }
            }
        }

        if activeOpenings.isEmpty {
            return buildWholeWall(outline: outline, baseElevation: baseElevation, hStart: hStart, hEnd: hEnd)
        }

        cutCoords.sort()
        var uniqueCuts: [Double] = []
        for c in cutCoords {
            if let last = uniqueCuts.last, abs(c - last) <= 1e-3 { continue }
            uniqueCuts.append(c)
        }

        var stations: [Station] = [
            Station(left: L0, right: R0, sValue: nil, topYLeft: topElevation(at: L0), topYRight: topElevation(at: R0))
        ]
        for s in uniqueCuts {
            let tL = (s - sL0) / (sL1 - sL0)
            let tR = (s - sR0) / (sR1 - sR0)
            let ptL = PlanPoint(L0.x + tL * (L1.x - L0.x), L0.y + tL * (L1.y - L0.y))
            let ptR = PlanPoint(R0.x + tR * (R1.x - R0.x), R0.y + tR * (R1.y - R0.y))
            stations.append(Station(left: ptL, right: ptR, sValue: s, topYLeft: topElevation(at: ptL), topYRight: topElevation(at: ptR)))
        }
        stations.append(
            Station(left: L1, right: R1, sValue: nil, topYLeft: topElevation(at: L1), topYRight: topElevation(at: R1))
        )

        let sa = Polygon2D.signedArea(outline)
        let windingSign = sa >= 0 ? 1.0 : -1.0

        var leftMesh = TriMesh()
        var rightMesh = TriMesh()
        var topMesh = TriMesh()
        var endsMesh = TriMesh()

        var segBands: [[HeightBand]] = []
        segBands.reserveCapacity(stations.count - 1)

        for i in 0..<(stations.count - 1) {
            let stA = stations[i]
            let stB = stations[i + 1]
            let segS0 = stA.sValue ?? sBodyMin
            let segS1 = stB.sValue ?? sBodyMax
            let sMid = 0.5 * (segS0 + segS1)

            var holes: [(Double, Double)] = []
            for op in activeOpenings {
                if sMid >= op.s0 && sMid <= op.s1 {
                    let hb = max(0.0, op.elev)
                    let ht = max(hb, op.elev + op.height)
                    if ht > hb + 1e-4 {
                        holes.append((hb, ht))
                    }
                }
            }

            let maxRelH = max(stA.topYLeft, stA.topYRight, stB.topYLeft, stB.topYRight) - baseElevation
            let bands = computeSolidBands(holes: holes, maxHeight: maxRelH)
            segBands.append(bands)

            for band in bands {
                let yBotA_L = min(baseElevation + band.bot, stA.topYLeft)
                let yBotA_R = min(baseElevation + band.bot, stA.topYRight)
                let yBotB_L = min(baseElevation + band.bot, stB.topYLeft)
                let yBotB_R = min(baseElevation + band.bot, stB.topYRight)

                let yTopA_L: Double
                let yTopA_R: Double
                let yTopB_L: Double
                let yTopB_R: Double
                if let fixedTop = band.top {
                    yTopA_L = min(baseElevation + fixedTop, stA.topYLeft)
                    yTopA_R = min(baseElevation + fixedTop, stA.topYRight)
                    yTopB_L = min(baseElevation + fixedTop, stB.topYLeft)
                    yTopB_R = min(baseElevation + fixedTop, stB.topYRight)
                } else {
                    yTopA_L = stA.topYLeft
                    yTopA_R = stA.topYRight
                    yTopB_L = stB.topYLeft
                    yTopB_R = stB.topYRight
                }

                // Left side face: stA.left -> stB.left
                appendSideQuad(
                    into: &leftMesh,
                    p0: stA.left, p1: stB.left,
                    y0Bot: yBotA_L, y1Bot: yBotB_L,
                    y0Top: yTopA_L, y1Top: yTopB_L,
                    windingSign: windingSign
                )

                // Right side face: stB.right -> stA.right
                appendSideQuad(
                    into: &rightMesh,
                    p0: stB.right, p1: stA.right,
                    y0Bot: yBotB_R, y1Bot: yBotA_R,
                    y0Top: yTopB_R, y1Top: yTopA_R,
                    windingSign: windingSign
                )

                // Top cap (+Y) and bottom cap (-Y)
                let quadPts = [stA.left, stB.left, stB.right, stA.right]
                appendQuadCap(
                    into: &topMesh,
                    points: quadPts,
                    ys: [yTopA_L, yTopB_L, yTopB_R, yTopA_R],
                    facingUp: true,
                    windingSign: windingSign
                )
                appendQuadCap(
                    into: &topMesh,
                    points: quadPts,
                    ys: [yBotA_L, yBotB_L, yBotB_R, yBotA_R],
                    facingUp: false,
                    windingSign: windingSign
                )
            }
        }

        // End caps and opening jambs (wallEnds)
        for k in 0..<stations.count {
            let st = stations[k]
            let leftBands = k > 0 ? segBands[k - 1] : []
            let rightBands = k < segBands.count ? segBands[k] : []
            let maxL = max(st.topYLeft, st.topYRight) - baseElevation

            let endExposed = subtractBands(leftBands, rightBands, maxHeight: maxL)
            for (b0, b1) in endExposed {
                let y0L = min(baseElevation + b0, st.topYLeft)
                let y0R = min(baseElevation + b0, st.topYRight)
                let y1L = min(baseElevation + b1, st.topYLeft)
                let y1R = min(baseElevation + b1, st.topYRight)
                appendSideQuad(
                    into: &endsMesh,
                    p0: st.left, p1: st.right,
                    y0Bot: y0L, y1Bot: y0R,
                    y0Top: y1L, y1Top: y1R,
                    windingSign: windingSign
                )
            }

            let startExposed = subtractBands(rightBands, leftBands, maxHeight: maxL)
            for (b0, b1) in startExposed {
                let y0L = min(baseElevation + b0, st.topYLeft)
                let y0R = min(baseElevation + b0, st.topYRight)
                let y1L = min(baseElevation + b1, st.topYLeft)
                let y1R = min(baseElevation + b1, st.topYRight)
                appendSideQuad(
                    into: &endsMesh,
                    p0: st.right, p1: st.left,
                    y0Bot: y0R, y1Bot: y0L,
                    y0Top: y1R, y1Top: y1L,
                    windingSign: windingSign
                )
            }
        }

        return (leftMesh, rightMesh, topMesh, endsMesh)
    }

    private static func buildWholeWall(
        outline: [PlanPoint],
        baseElevation: Double,
        hStart: Double,
        hEnd: Double
    ) -> (left: TriMesh, right: TriMesh, top: TriMesh, ends: TriMesh) {
        let count = outline.count
        guard count >= 4, count % 2 == 0 else {
            return (TriMesh(), TriMesh(), TriMesh(), TriMesh())
        }
        let half = count / 2
        let sa = Polygon2D.signedArea(outline)
        guard abs(sa) > 1e-9 else {
            return (TriMesh(), TriMesh(), TriMesh(), TriMesh())
        }
        let windingSign = sa >= 0 ? 1.0 : -1.0

        var topYs = [Double](repeating: baseElevation + hStart, count: count)
        if abs(hEnd - hStart) > 1e-9 && half >= 2 {
            for i in 0..<half {
                let t = Double(i) / Double(half - 1)
                let y = baseElevation + hStart + (hEnd - hStart) * t
                topYs[i] = y
                topYs[count - 1 - i] = y
            }
        }

        var leftMesh = TriMesh()
        var rightMesh = TriMesh()
        var topMesh = TriMesh()
        var endsMesh = TriMesh()

        for i in 0..<(half - 1) {
            appendSideQuad(
                into: &leftMesh,
                p0: outline[i], p1: outline[i + 1],
                y0Bot: baseElevation, y1Bot: baseElevation,
                y0Top: topYs[i], y1Top: topYs[i + 1],
                windingSign: windingSign
            )
        }

        for i in half..<(count - 1) {
            appendSideQuad(
                into: &rightMesh,
                p0: outline[i], p1: outline[i + 1],
                y0Bot: baseElevation, y1Bot: baseElevation,
                y0Top: topYs[i], y1Top: topYs[i + 1],
                windingSign: windingSign
            )
        }

        // End cap (leftEnd -> rightEnd) and start cap (rightStart -> leftStart)
        appendSideQuad(
            into: &endsMesh,
            p0: outline[half - 1], p1: outline[half],
            y0Bot: baseElevation, y1Bot: baseElevation,
            y0Top: topYs[half - 1], y1Top: topYs[half],
            windingSign: windingSign
        )
        appendSideQuad(
            into: &endsMesh,
            p0: outline[count - 1], p1: outline[0],
            y0Bot: baseElevation, y1Bot: baseElevation,
            y0Top: topYs[count - 1], y1Top: topYs[0],
            windingSign: windingSign
        )

        // Bottom cap (-Y) and Top cap (+Y)
        topMesh.append(MeshBuilder.floor(points: outline, elevation: baseElevation, facingUp: false))
        if abs(hEnd - hStart) <= 1e-9 {
            topMesh.append(MeshBuilder.floor(points: outline, elevation: baseElevation + hStart, facingUp: true))
        } else {
            appendSlopedPolygonTop(into: &topMesh, points: outline, topYs: topYs, signedArea: sa)
        }

        return (leftMesh, rightMesh, topMesh, endsMesh)
    }

    // MARK: - Baseboard Cutouts

    private static func buildCutBaseboard(
        wall: HomeWall,
        bbOutline: [PlanPoint],
        baseElevation: Double,
        bbHeight: Double,
        openings: [WallOpening]
    ) -> TriMesh {
        let dx = wall.end.x - wall.start.x
        let dy = wall.end.y - wall.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return TriMesh() }
        let ux = dx / length
        let uy = dy / length

        let S0 = bbOutline[0]
        let S1 = bbOutline[1]
        let O1 = bbOutline[2]
        let O0 = bbOutline[3]

        let sS0 = (S0.x - wall.start.x) * ux + (S0.y - wall.start.y) * uy
        let sS1 = (S1.x - wall.start.x) * ux + (S1.y - wall.start.y) * uy
        let sO0 = (O0.x - wall.start.x) * ux + (O0.y - wall.start.y) * uy
        let sO1 = (O1.x - wall.start.x) * ux + (O1.y - wall.start.y) * uy

        let sMin = max(min(sS0, sS1), min(sO0, sO1))
        let sMax = min(max(sS0, sS1), max(sO0, sO1))
        guard sMax > sMin + 1e-3, abs(sS1 - sS0) > 1e-6, abs(sO1 - sO0) > 1e-6 else {
            return MeshBuilder.prism(outline: bbOutline, bottom: baseElevation, top: baseElevation + bbHeight)
        }

        // Note: For right baseboards, S0->S1 runs from end toward start (sS0 > sS1).
        var intervals: [(Double, Double)] = []
        for op in openings {
            let a = max(sMin, op.s0)
            let b = min(sMax, op.s1)
            if b > a + 1e-3 {
                intervals.append((a, b))
            }
        }
        intervals.sort { $0.0 < $1.0 }
        var merged: [(Double, Double)] = []
        for iv in intervals {
            if let last = merged.last, iv.0 <= last.1 + 1e-3 {
                merged[merged.count - 1].1 = max(last.1, iv.1)
            } else {
                merged.append(iv)
            }
        }

        var solidIntervals: [(Double, Double)] = []
        var cur = sMin
        for (a, b) in merged {
            if a > cur + 1e-3 {
                solidIntervals.append((cur, a))
            }
            cur = max(cur, b)
        }
        if sMax > cur + 1e-3 {
            solidIntervals.append((cur, sMax))
        }

        var mesh = TriMesh()
        for (idx, (a, b)) in solidIntervals.enumerated() {
            let useStartCap = idx == 0 && abs(a - sMin) <= 1e-3
            let useEndCap = idx == solidIntervals.count - 1 && abs(b - sMax) <= 1e-3

            let ptSA: PlanPoint
            let ptOA: PlanPoint
            let ptSB: PlanPoint
            let ptOB: PlanPoint

            if sS1 >= sS0 {
                ptSA = useStartCap ? S0 : lerpPoint(S0, S1, (a - sS0) / (sS1 - sS0))
                ptOA = useStartCap ? O0 : lerpPoint(O0, O1, (a - sO0) / (sO1 - sO0))
                ptSB = useEndCap ? S1 : lerpPoint(S0, S1, (b - sS0) / (sS1 - sS0))
                ptOB = useEndCap ? O1 : lerpPoint(O0, O1, (b - sO0) / (sO1 - sO0))
            } else {
                ptSA = useEndCap ? S0 : lerpPoint(S0, S1, (b - sS0) / (sS1 - sS0))
                ptOA = useEndCap ? O0 : lerpPoint(O0, O1, (b - sO0) / (sO1 - sO0))
                ptSB = useStartCap ? S1 : lerpPoint(S0, S1, (a - sS0) / (sS1 - sS0))
                ptOB = useStartCap ? O1 : lerpPoint(O0, O1, (a - sO0) / (sO1 - sO0))
            }

            let segOutline = [ptSA, ptSB, ptOB, ptOA]
            mesh.append(MeshBuilder.prism(outline: segOutline, bottom: baseElevation, top: baseElevation + bbHeight))
        }
        return mesh
    }

    // MARK: - Helpers

    private static func lerpPoint(_ a: PlanPoint, _ b: PlanPoint, _ t: Double) -> PlanPoint {
        PlanPoint(a.x + t * (b.x - a.x), a.y + t * (b.y - a.y))
    }

    private static func computeSolidBands(holes: [(Double, Double)], maxHeight: Double) -> [HeightBand] {
        guard !holes.isEmpty else {
            return [HeightBand(bot: 0.0, top: nil)]
        }
        let sorted = holes.sorted { $0.0 < $1.0 }
        var merged: [(Double, Double)] = []
        for h in sorted {
            if let last = merged.last, h.0 <= last.1 + 1e-4 {
                merged[merged.count - 1].1 = max(last.1, h.1)
            } else {
                merged.append(h)
            }
        }
        var bands: [HeightBand] = []
        var cur = 0.0
        for (hb, ht) in merged {
            if hb > cur + 1e-4 {
                bands.append(HeightBand(bot: cur, top: hb))
            }
            cur = max(cur, ht)
        }
        if cur < maxHeight - 1e-4 {
            bands.append(HeightBand(bot: cur, top: nil))
        }
        return bands
    }

    private static func subtractBands(_ a: [HeightBand], _ b: [HeightBand], maxHeight: Double) -> [(Double, Double)] {
        let resolvedA = a.map { ($0.bot, $0.top ?? maxHeight) }.filter { $0.1 > $0.0 + 1e-4 }
        let resolvedB = b.map { ($0.bot, $0.top ?? maxHeight) }.filter { $0.1 > $0.0 + 1e-4 }
        var result: [(Double, Double)] = []
        for (a0, a1) in resolvedA {
            var remaining = [(a0, a1)]
            for (b0, b1) in resolvedB {
                var next: [(Double, Double)] = []
                for (r0, r1) in remaining {
                    if b1 <= r0 + 1e-4 || b0 >= r1 - 1e-4 {
                        next.append((r0, r1))
                    } else {
                        if b0 > r0 + 1e-4 { next.append((r0, b0)) }
                        if b1 < r1 - 1e-4 { next.append((b1, r1)) }
                    }
                }
                remaining = next
            }
            result.append(contentsOf: remaining)
        }
        return result
    }

    private static func appendSideQuad(
        into mesh: inout TriMesh,
        p0: PlanPoint,
        p1: PlanPoint,
        y0Bot: Double,
        y1Bot: Double,
        y0Top: Double,
        y1Top: Double,
        windingSign: Double
    ) {
        let dx = p1.x - p0.x
        let dz = p1.y - p0.y
        let len = hypot(dx, dz)
        guard len > 1e-9 else { return }
        guard (y0Top - y0Bot) > 1e-6 || (y1Top - y1Bot) > 1e-6 else { return }

        let n = Vec3(x: windingSign * dz / len, y: 0.0, z: -windingSign * dx / len)
        let base = UInt32(mesh.positions.count)
        mesh.positions.append(Vec3(x: p0.x, y: y0Bot, z: p0.y))
        mesh.positions.append(Vec3(x: p1.x, y: y1Bot, z: p1.y))
        mesh.positions.append(Vec3(x: p1.x, y: y1Top, z: p1.y))
        mesh.positions.append(Vec3(x: p0.x, y: y0Top, z: p0.y))
        mesh.normals.append(contentsOf: [n, n, n, n])

        if windingSign > 0 {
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

    private static func appendQuadCap(
        into mesh: inout TriMesh,
        points: [PlanPoint],
        ys: [Double],
        facingUp: Bool,
        windingSign: Double
    ) {
        let sa = Polygon2D.signedArea(points)
        guard abs(sa) > 1e-9 else { return }
        let v0 = Vec3(x: points[0].x, y: ys[0], z: points[0].y)
        let v1 = Vec3(x: points[1].x, y: ys[1], z: points[1].y)
        let v2 = Vec3(x: points[2].x, y: ys[2], z: points[2].y)
        let v3 = Vec3(x: points[3].x, y: ys[3], z: points[3].y)

        let flip = (facingUp && sa > 0) || (!facingUp && sa < 0)
        // Compute triangle normal matching desired facing
        let pA = v0
        let pB = flip ? v2 : v1
        let pC = flip ? v1 : v2
        let e1 = Vec3(x: pB.x - pA.x, y: pB.y - pA.y, z: pB.z - pA.z)
        let e2 = Vec3(x: pC.x - pA.x, y: pC.y - pA.y, z: pC.z - pA.z)
        let cx = e1.y * e2.z - e1.z * e2.y
        let cy = e1.z * e2.x - e1.x * e2.z
        let cz = e1.x * e2.y - e1.y * e2.x
        let cLen = sqrt(cx * cx + cy * cy + cz * cz)
        let n = cLen > 1e-9
            ? Vec3(x: cx / cLen, y: cy / cLen, z: cz / cLen)
            : Vec3(x: 0.0, y: facingUp ? 1.0 : -1.0, z: 0.0)

        let base = UInt32(mesh.positions.count)
        mesh.positions.append(contentsOf: [v0, v1, v2, v3])
        mesh.normals.append(contentsOf: [n, n, n, n])
        if flip {
            mesh.indices.append(contentsOf: [
                base + 0, base + 2, base + 1,
                base + 0, base + 3, base + 2,
            ])
        } else {
            mesh.indices.append(contentsOf: [
                base + 0, base + 1, base + 2,
                base + 0, base + 2, base + 3,
            ])
        }
    }

    private static func appendSlopedPolygonTop(
        into mesh: inout TriMesh,
        points: [PlanPoint],
        topYs: [Double],
        signedArea: Double
    ) {
        let tris = Polygon2D.triangulate(points)
        guard !tris.isEmpty else { return }
        let shouldFlip = signedArea > 0
        for t in stride(from: 0, to: tris.count, by: 3) {
            let i0 = tris[t]
            let i1 = shouldFlip ? tris[t + 2] : tris[t + 1]
            let i2 = shouldFlip ? tris[t + 1] : tris[t + 2]
            let p0 = Vec3(x: points[i0].x, y: topYs[i0], z: points[i0].y)
            let p1 = Vec3(x: points[i1].x, y: topYs[i1], z: points[i1].y)
            let p2 = Vec3(x: points[i2].x, y: topYs[i2], z: points[i2].y)
            let e1 = Vec3(x: p1.x - p0.x, y: p1.y - p0.y, z: p1.z - p0.z)
            let e2 = Vec3(x: p2.x - p0.x, y: p2.y - p0.y, z: p2.z - p0.z)
            let cx = e1.y * e2.z - e1.z * e2.y
            let cy = e1.z * e2.x - e1.x * e2.z
            let cz = e1.x * e2.y - e1.y * e2.x
            let len = sqrt(cx * cx + cy * cy + cz * cz)
            let n = len > 1e-9 ? Vec3(x: cx / len, y: cy / len, z: cz / len) : Vec3(x: 0, y: 1, z: 0)
            let base = UInt32(mesh.positions.count)
            mesh.positions.append(contentsOf: [p0, p1, p2])
            mesh.normals.append(contentsOf: [n, n, n])
            mesh.indices.append(contentsOf: [base, base + 1, base + 2])
        }
    }

    private static func pieceFootprint(_ piece: HomePiece) -> [PlanPoint] {
        let ca = cos(piece.angle)
        let sa = sin(piece.angle)
        let hw = piece.width * 0.5
        let hd = piece.depth * 0.5
        return [
            PlanPoint(piece.x - hw * ca + hd * sa, piece.y - hw * sa - hd * ca),
            PlanPoint(piece.x + hw * ca + hd * sa, piece.y + hw * sa - hd * ca),
            PlanPoint(piece.x + hw * ca - hd * sa, piece.y + hw * sa + hd * ca),
            PlanPoint(piece.x - hw * ca - hd * sa, piece.y - hw * sa + hd * ca),
        ]
    }

    private static func convexPolygonsIntersect(_ a: [PlanPoint], _ b: [PlanPoint]) -> Bool {
        let tol = 1e-4
        func separated(by edgesOf: [PlanPoint]) -> Bool {
            for i in 0..<edgesOf.count {
                let p0 = edgesOf[i]
                let p1 = edgesOf[(i + 1) % edgesOf.count]
                let nx = -(p1.y - p0.y)
                let ny = p1.x - p0.x
                let len = hypot(nx, ny)
                guard len > 1e-12 else { continue }
                let ux = nx / len
                let uy = ny / len

                var minA = Double.infinity
                var maxA = -Double.infinity
                for p in a {
                    let proj = p.x * ux + p.y * uy
                    if proj < minA { minA = proj }
                    if proj > maxA { maxA = proj }
                }

                var minB = Double.infinity
                var maxB = -Double.infinity
                for p in b {
                    let proj = p.x * ux + p.y * uy
                    if proj < minB { minB = proj }
                    if proj > maxB { maxB = proj }
                }

                if maxA <= minB + tol || maxB <= minA + tol {
                    return true
                }
            }
            return false
        }
        return !separated(by: a) && !separated(by: b)
    }

    static func materialName(_ prefix: String, _ color: UInt32) -> String {
        let rgb = color & 0xFFFFFF
        let hex = String(rgb, radix: 16, uppercase: false)
        let padded = String(repeating: "0", count: max(0, 6 - hex.count)) + hex
        return "\(prefix)_\(padded)"
    }
}
