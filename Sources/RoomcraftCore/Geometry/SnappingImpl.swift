import Foundation

private let snapEpsilon = 1e-6

private func normalizeAngle(_ radians: Double) -> Double {
    let twoPi = 2.0 * Double.pi
    var a = radians.truncatingRemainder(dividingBy: twoPi)
    if a < 0 { a += twoPi }
    if a >= twoPi { a = 0 }
    return a == 0 ? 0 : a
}

private func shortestSignedAngleDiff(from a: Double, to b: Double) -> Double {
    let twoPi = 2.0 * Double.pi
    var d = (b - a).truncatingRemainder(dividingBy: twoPi)
    if d > .pi { d -= twoPi }
    if d < -.pi { d += twoPi }
    return d
}

private func sameAngleMod90(_ a: Double, _ b: Double) -> Bool {
    let quarter = Double.pi / 2.0
    let diff = abs(shortestSignedAngleDiff(from: a, to: b))
    let rem = diff.truncatingRemainder(dividingBy: quarter)
    return min(rem, quarter - rem) < 1e-4
}

private func cleanZero(_ value: Double) -> Double {
    abs(value) < 1e-12 ? 0 : value
}

private func formatDimension(_ value: Double) -> String {
    let v = cleanZero(value)
    let rounded = v.rounded()
    if abs(v - rounded) < 1e-6 {
        return "\(Int(rounded == 0 ? 0 : rounded))"
    }
    return String(format: "%.1f", v)
}

private func dot(_ a: PlanPoint, _ b: PlanPoint) -> Double {
    a.x * b.x + a.y * b.y
}

private func dist(_ a: PlanPoint, _ b: PlanPoint) -> Double {
    hypot(a.x - b.x, a.y - b.y)
}

private struct StraightWall {
    let id: String
    let start: PlanPoint
    let end: PlanPoint
    let thickness: Double
    let length: Double
    let u: PlanPoint     // unit tangent along wall
    let n: PlanPoint     // unit normal (+90 deg clockwise on screen, y down)
    let angle: Double    // normalized in [0, 2*pi)

    init?(_ wall: WallGeometryInput) {
        if let arc = wall.arcExtent, abs(arc) >= 1e-9 { return nil }
        let dx = wall.end.x - wall.start.x
        let dy = wall.end.y - wall.start.y
        let len = hypot(dx, dy)
        guard len > 1e-9 else { return nil }
        self.id = wall.id
        self.start = wall.start
        self.end = wall.end
        self.thickness = wall.thickness
        self.length = len
        let ux = dx / len
        let uy = dy / len
        self.u = PlanPoint(ux, uy)
        self.n = PlanPoint(-uy, ux)
        self.angle = normalizeAngle(atan2(dy, dx))
    }

    func project(_ p: PlanPoint) -> (t: Double, s: Double) {
        let rel = PlanPoint(p.x - start.x, p.y - start.y)
        return (dot(rel, u), dot(rel, n))
    }
}

extension PieceFootprint {
    func cornersImpl() -> [PlanPoint] {
        let hw = width / 2.0
        let hd = depth / 2.0
        let c = cos(angle)
        let s = sin(angle)
        let local: [(Double, Double)] = [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
        return local.map { (lx, ly) in
            PlanPoint(
                center.x + lx * c - ly * s,
                center.y + lx * s + ly * c
            )
        }
    }
}

func gridStepImpl(pixelsPerCm: Double) -> Double {
    let steps: [Double] = [1, 2, 5, 10, 20, 50, 100]
    guard pixelsPerCm > 0 else { return 100 }
    for step in steps where step * pixelsPerCm >= 4.0 - 1e-12 {
        return step
    }
    return 100
}

func snapLengthImpl(_ cm: Double, settings: SnapSettings) -> Double {
    guard settings.enabled else { return cm }
    let step = gridStepImpl(pixelsPerCm: settings.pixelsPerCm)
    let snapped = (cm / step).rounded() * step
    return snapped == 0 ? 0 : snapped
}

func snapAngleImpl(_ radians: Double, wallAngles: [Double], settings: SnapSettings) -> Double {
    guard settings.enabled else { return radians }
    let stepRad = settings.angleStepDegrees * .pi / 180.0
    var best = radians
    var bestDist = Double.infinity

    if stepRad > 1e-9 {
        let gridCand = (radians / stepRad).rounded() * stepRad
        best = gridCand
        bestDist = abs(shortestSignedAngleDiff(from: radians, to: gridCand))
        let halfStep = stepRad / 2.0
        for wallAngle in wallAngles {
            for k in 0..<4 {
                let cand = wallAngle + Double(k) * (.pi / 2.0)
                let d = abs(shortestSignedAngleDiff(from: radians, to: cand))
                if d < halfStep && d < bestDist - 1e-12 {
                    bestDist = d
                    best = cand
                }
            }
        }
    } else {
        for wallAngle in wallAngles {
            for k in 0..<4 {
                let cand = wallAngle + Double(k) * (.pi / 2.0)
                let d = abs(shortestSignedAngleDiff(from: radians, to: cand))
                if d < bestDist {
                    bestDist = d
                    best = cand
                }
            }
        }
    }

    return normalizeAngle(best)
}

func snapPointImpl(_ p: PlanPoint, walls: [WallGeometryInput], settings: SnapSettings) -> PlanPoint {
    guard settings.enabled else { return p }
    let threshold = settings.thresholdCm
    var bestPoint: PlanPoint?
    var bestDist = Double.infinity
    var bestPriority = Int.max

    func consider(_ candidate: PlanPoint, priority: Int) {
        let d = dist(p, candidate)
        guard d <= threshold + 1e-12 else { return }
        if d < bestDist - 1e-12 || (abs(d - bestDist) <= 1e-12 && priority < bestPriority) {
            bestDist = d
            bestPoint = candidate
            bestPriority = priority
        }
    }

    for w in walls {
        consider(w.start, priority: 0)
        consider(w.end, priority: 0)
    }

    let outlines = WallGeometry.outlines(walls)
    for w in walls {
        if let pts = outlines[w.id] {
            for pt in pts {
                consider(pt, priority: 1)
            }
        }
    }

    if let bestPoint {
        return bestPoint
    }
    return PlanPoint(
        snapLengthImpl(p.x, settings: settings),
        snapLengthImpl(p.y, settings: settings)
    )
}

func snapWallEndImpl(start: PlanPoint, proposedEnd: PlanPoint, walls: [WallGeometryInput],
                     settings: SnapSettings) -> WallEndSnap {
    if !settings.enabled {
        let dx = proposedEnd.x - start.x
        let dy = proposedEnd.y - start.y
        let length = hypot(dx, dy)
        let angleDeg = length < 1e-9 ? 0.0 : cleanZero(atan2(-dy, dx) * 180.0 / .pi)
        return WallEndSnap(end: proposedEnd, joinedWallId: nil, length: length, angleDegrees: angleDeg, guides: [])
    }

    let threshold = settings.thresholdCm
    var bestJoin: (wallId: String, point: PlanPoint, dist: Double)?

    for w in walls {
        for pt in [w.start, w.end] {
            let d = dist(proposedEnd, pt)
            if d <= threshold + 1e-12 {
                if bestJoin == nil || d < bestJoin!.dist {
                    bestJoin = (w.id, pt, d)
                }
            }
        }
    }

    let finalEnd: PlanPoint
    let joinedWallId: String?

    if let join = bestJoin {
        finalEnd = join.point
        joinedWallId = join.wallId
    } else {
        joinedWallId = nil
        let dx = proposedEnd.x - start.x
        let dy = proposedEnd.y - start.y
        let rawLen = hypot(dx, dy)
        if rawLen < 1e-9 {
            finalEnd = start
        } else {
            let rawAngle = atan2(dy, dx)
            let wallAngles = walls.compactMap { w -> Double? in
                let wdx = w.end.x - w.start.x
                let wdy = w.end.y - w.start.y
                guard hypot(wdx, wdy) > 1e-9 else { return nil }
                return atan2(wdy, wdx)
            }
            let snappedAngle = snapAngleImpl(rawAngle, wallAngles: wallAngles, settings: settings)
            let snappedLen = max(0.0, snapLengthImpl(rawLen, settings: settings))
            finalEnd = PlanPoint(
                start.x + snappedLen * cos(snappedAngle),
                start.y + snappedLen * sin(snappedAngle)
            )
        }
    }

    let dx = finalEnd.x - start.x
    let dy = finalEnd.y - start.y
    let length = hypot(dx, dy)
    let angleDegrees = length < 1e-9 ? 0.0 : cleanZero(atan2(-dy, dx) * 180.0 / .pi)
    let guides = [
        SnapGuide(kind: .length, from: start, to: finalEnd, label: "\(formatDimension(length)) cm"),
        SnapGuide(kind: .angle, from: start, to: finalEnd, label: "\(formatDimension(angleDegrees)) deg")
    ]
    return WallEndSnap(end: finalEnd, joinedWallId: joinedWallId, length: length, angleDegrees: angleDegrees, guides: guides)
}

func snapPieceImpl(_ moving: PieceFootprint, proposedCenter: PlanPoint, walls: [WallGeometryInput],
                   others: [PieceFootprint], settings: SnapSettings) -> PieceSnap {
    guard settings.enabled else {
        return PieceSnap(center: proposedCenter, angle: moving.angle, depth: nil, wallId: nil, guides: [])
    }

    let threshold = settings.thresholdCm
    let straightWalls = walls.compactMap(StraightWall.init)

    // Rule 1: Door / Window
    if moving.isDoorOrWindow {
        var bestWall: (wall: StraightWall, t: Double, absS: Double)?
        for w in straightWalls {
            let (t, s) = w.project(proposedCenter)
            guard t >= -snapEpsilon && t <= w.length + snapEpsilon else { continue }
            let absS = abs(s)
            guard absS <= w.thickness / 2.0 + threshold + 1e-12 else { continue }
            if bestWall == nil || absS < bestWall!.absS {
                bestWall = (w, min(max(t, 0), w.length), absS)
            }
        }
        if let match = bestWall {
            let w = match.wall
            let center = PlanPoint(w.start.x + match.t * w.u.x, w.start.y + match.t * w.u.y)
            let opposite = normalizeAngle(w.angle + .pi)
            let dSame = abs(shortestSignedAngleDiff(from: moving.angle, to: w.angle))
            let dOpp = abs(shortestSignedAngleDiff(from: moving.angle, to: opposite))
            let angle = dOpp < dSame ? opposite : w.angle
            let guide = SnapGuide(kind: .wall, from: w.start, to: w.end)
            return PieceSnap(center: center, angle: angle, depth: w.thickness, wallId: w.id, guides: [guide])
        }
    }

    var currentCenter = proposedCenter
    var currentAngle = normalizeAngle(moving.angle)
    var snappedWallId: String?
    var guides: [SnapGuide] = []

    // Rule 2: Other piece against wall face
    if !moving.isDoorOrWindow {
        var bestFace: (wall: StraightWall, t: Double, side: Double, gap: Double, targetAngle: Double, angleDiff: Double)?
        for w in straightWalls {
            let (t, s) = w.project(proposedCenter)
            guard t >= -snapEpsilon && t <= w.length + snapEpsilon else { continue }
            let clampedT = min(max(t, 0), w.length)
            for side in [1.0, -1.0] {
                let dFace = side * s - w.thickness / 2.0
                let gap = abs(dFace - moving.depth / 2.0)
                guard gap <= threshold + 1e-12 else { continue }
                let targetAngle = side > 0 ? w.angle : normalizeAngle(w.angle + .pi)
                let angleDiff = abs(shortestSignedAngleDiff(from: moving.angle, to: targetAngle))
                if let current = bestFace {
                    if gap < current.gap - 1e-12 || (abs(gap - current.gap) <= 1e-12 && angleDiff < current.angleDiff) {
                        bestFace = (w, clampedT, side, gap, targetAngle, angleDiff)
                    }
                } else {
                    bestFace = (w, clampedT, side, gap, targetAngle, angleDiff)
                }
            }
        }

        if let match = bestFace {
            let w = match.wall
            let offset = match.side * (w.thickness / 2.0 + moving.depth / 2.0)
            currentCenter = PlanPoint(
                w.start.x + match.t * w.u.x + offset * w.n.x,
                w.start.y + match.t * w.u.y + offset * w.n.y
            )
            currentAngle = match.targetAngle
            snappedWallId = w.id

            let faceOffset = match.side * (w.thickness / 2.0)
            let faceStart = PlanPoint(w.start.x + faceOffset * w.n.x, w.start.y + faceOffset * w.n.y)
            let faceEnd = PlanPoint(w.end.x + faceOffset * w.n.x, w.end.y + faceOffset * w.n.y)
            guides.append(SnapGuide(kind: .wall, from: faceStart, to: faceEnd))
        }
    }

    // Rule 3: Alignment with other pieces of the same angle (mod 90 deg)
    let eligibleOthers = others.filter { $0.id != moving.id && sameAngleMod90(currentAngle, $0.angle) }
    let uAxis = PlanPoint(cos(currentAngle), sin(currentAngle))
    let vAxis = PlanPoint(-sin(currentAngle), cos(currentAngle))
    let axesToCheck: [(axis: PlanPoint, perp: PlanPoint, isU: Bool)] = snappedWallId != nil
        ? [(uAxis, vAxis, true)]
        : [(uAxis, vAxis, true), (vAxis, uAxis, false)]

    var alignedU = false
    var alignedV = false

    func lineValues(footprint: PieceFootprint, axis: PlanPoint) -> [Double] {
        let pts = footprint.corners
        let projs = pts.map { dot($0, axis) }
        let minP = projs.min() ?? dot(footprint.center, axis)
        let midP = dot(footprint.center, axis)
        let maxP = projs.max() ?? dot(footprint.center, axis)
        return [minP, midP, maxP]
    }

    for entry in axesToCheck where !eligibleOthers.isEmpty {
        let probe = PieceFootprint(
            id: moving.id, center: currentCenter,
            width: moving.width, depth: moving.depth,
            angle: currentAngle, isDoorOrWindow: moving.isDoorOrWindow
        )
        let mVals = lineValues(footprint: probe, axis: entry.axis)

        var bestMatch: (delta: Double, coord: Double, other: PieceFootprint, dist: Double)?
        for other in eligibleOthers {
            let oVals = lineValues(footprint: other, axis: entry.axis)
            for idx in 0..<3 {
                let delta = oVals[idx] - mVals[idx]
                let d = abs(delta)
                guard d <= threshold + 1e-12 else { continue }
                if bestMatch == nil || d < bestMatch!.dist - 1e-12 {
                    bestMatch = (delta, oVals[idx], other, d)
                }
            }
        }

        if let match = bestMatch {
            currentCenter = PlanPoint(
                currentCenter.x + match.delta * entry.axis.x,
                currentCenter.y + match.delta * entry.axis.y
            )
            if entry.isU { alignedU = true } else { alignedV = true }

            let snappedMoving = PieceFootprint(
                id: moving.id, center: currentCenter,
                width: moving.width, depth: moving.depth,
                angle: currentAngle, isDoorOrWindow: moving.isDoorOrWindow
            )
            let allPerp = (snappedMoving.corners + match.other.corners).map { dot($0, entry.perp) }
            if let minPerp = allPerp.min(), let maxPerp = allPerp.max() {
                let from = PlanPoint(
                    entry.axis.x * match.coord + entry.perp.x * minPerp,
                    entry.axis.y * match.coord + entry.perp.y * minPerp
                )
                let to = PlanPoint(
                    entry.axis.x * match.coord + entry.perp.x * maxPerp,
                    entry.axis.y * match.coord + entry.perp.y * maxPerp
                )
                guides.append(SnapGuide(kind: .alignment, from: from, to: to))
            }
        }
    }

    // Rule 4: Grid fallback when not wall-snapped
    if snappedWallId == nil {
        if !alignedU && !alignedV {
            currentCenter = PlanPoint(
                snapLengthImpl(proposedCenter.x, settings: settings),
                snapLengthImpl(proposedCenter.y, settings: settings)
            )
        } else if alignedU != alignedV {
            let isAxisAligned = abs(sin(currentAngle)) < 1e-6 || abs(cos(currentAngle)) < 1e-6
            if isAxisAligned {
                let uIsHorizontal = abs(cos(currentAngle)) >= abs(sin(currentAngle))
                let xAligned = (uIsHorizontal && alignedU) || (!uIsHorizontal && alignedV)
                if !xAligned {
                    currentCenter.x = snapLengthImpl(currentCenter.x, settings: settings)
                } else {
                    currentCenter.y = snapLengthImpl(currentCenter.y, settings: settings)
                }
            }
        }
    }

    return PieceSnap(center: currentCenter, angle: currentAngle, depth: nil, wallId: snappedWallId, guides: guides)
}
