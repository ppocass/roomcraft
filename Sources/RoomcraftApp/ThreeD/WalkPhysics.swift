#if os(macOS)
import Foundation
import RoomcraftCore

enum WalkInteractiveKind: Sendable {
    case doorOrWindow
    case light
}

struct WalkFrameState: Sendable {
    var feetPosition: Vec3
    var eyePosition: Vec3
    var yaw: Double
    var pitch: Double
    var forward: Vec3
    var fieldOfView: Double
    var isFlying: Bool
    var isSprinting: Bool
}

struct WalkWallOpening: Sendable {
    var pieceId: String
    var s0: Double
    var s1: Double
    var minY: Double
    var maxY: Double
}

struct WalkPolygonCollider: Sendable {
    var points: [PlanPoint]
    var minX: Double
    var maxX: Double
    var minZ: Double
    var maxZ: Double
    var minY: Double
    var maxY: Double

    init(points: [PlanPoint], minY: Double, maxY: Double) {
        self.points = points
        var loX = Double.infinity
        var hiX = -Double.infinity
        var loZ = Double.infinity
        var hiZ = -Double.infinity
        for p in points {
            if p.x < loX { loX = p.x }
            if p.x > hiX { hiX = p.x }
            if p.y < loZ { loZ = p.y }
            if p.y > hiZ { hiZ = p.y }
        }
        self.minX = loX
        self.maxX = hiX
        self.minZ = loZ
        self.maxZ = hiZ
        self.minY = minY
        self.maxY = maxY
    }
}

struct WalkWallSpec: Sendable {
    var start: PlanPoint
    var end: PlanPoint
    var fullOutline: [PlanPoint]
    var isStraight: Bool
    var minY: Double
    var maxY: Double
    var openings: [WalkWallOpening]
    var fullPolygon: WalkPolygonCollider
}

struct WalkFurnitureCollider: Sendable {
    var center: PlanPoint
    var uX: PlanPoint
    var uZ: PlanPoint
    var halfW: Double
    var halfD: Double
    var minX: Double
    var maxX: Double
    var minZ: Double
    var maxZ: Double
    var minY: Double
    var maxY: Double
}

struct WalkDoorCollider: Sendable {
    var pieceId: String
    var box: WalkFurnitureCollider
}

struct WalkLevelFloor: Sendable {
    var id: String
    var elevation: Double
}

struct WalkRoomFloor: Sendable {
    var points: [PlanPoint]
    var minX: Double
    var maxX: Double
    var minZ: Double
    var maxZ: Double
    var elevation: Double

    init(points: [PlanPoint], elevation: Double) {
        self.points = points
        self.elevation = elevation
        var loX = Double.infinity
        var hiX = -Double.infinity
        var loZ = Double.infinity
        var hiZ = -Double.infinity
        for p in points {
            if p.x < loX { loX = p.x }
            if p.x > hiX { hiX = p.x }
            if p.y < loZ { loZ = p.y }
            if p.y > hiZ { hiZ = p.y }
        }
        self.minX = loX
        self.maxX = hiX
        self.minZ = loZ
        self.maxZ = hiZ
    }
}

struct WalkRoomCeiling: Sendable {
    var points: [PlanPoint]
    var minX: Double
    var maxX: Double
    var minZ: Double
    var maxZ: Double
    var elevation: Double

    init(points: [PlanPoint], elevation: Double) {
        self.points = points
        self.elevation = elevation
        var loX = Double.infinity
        var hiX = -Double.infinity
        var loZ = Double.infinity
        var hiZ = -Double.infinity
        for p in points {
            if p.x < loX { loX = p.x }
            if p.x > hiX { hiX = p.x }
            if p.y < loZ { loZ = p.y }
            if p.y > hiZ { hiZ = p.y }
        }
        self.minX = loX
        self.maxX = hiX
        self.minZ = loZ
        self.maxZ = hiZ
    }
}

struct WalkCollisionWorld: Sendable {
    var wallSpecs: [WalkWallSpec]
    var furnitureColliders: [WalkFurnitureCollider]
    var doorColliders: [WalkDoorCollider]
    var levelsSorted: [WalkLevelFloor]
    var roomFloors: [WalkRoomFloor]
    var roomCeilings: [WalkRoomCeiling]
    var interactiveKinds: [String: WalkInteractiveKind]
    var spawnPosition: Vec3
    var spawnYaw: Double

    static let empty = WalkCollisionWorld(
        wallSpecs: [],
        furnitureColliders: [],
        doorColliders: [],
        levelsSorted: [],
        roomFloors: [],
        roomCeilings: [],
        interactiveKinds: [:],
        spawnPosition: Vec3(x: 0, y: 0, z: 0),
        spawnYaw: -.pi * 0.5
    )

    static func build(from snapshot: HomeSnapshot, targetLevelId: String? = nil) -> WalkCollisionWorld {
        let levelsById = Dictionary(uniqueKeysWithValues: snapshot.levels.map { ($0.id, $0) })
        let defaultWallHeight = snapshot.wallHeight ?? 250.0

        let wallInputs = snapshot.walls.map {
            WallGeometryInput(
                id: $0.id,
                start: $0.start,
                end: $0.end,
                thickness: $0.thickness,
                arcExtent: $0.arcExtent,
                wallAtStart: $0.wallAtStart,
                wallAtEnd: $0.wallAtEnd
            )
        }
        let outlines = WallGeometry.outlines(wallInputs)

        let doorPieces = snapshot.pieces.filter {
            $0.kind == .doorOrWindow
                && $0.visible
                && $0.width > 0
                && $0.depth > 0
                && $0.height > 0
        }

        var wallSpecs: [WalkWallSpec] = []
        var matchedDoorIds: Set<String> = []
        for wall in snapshot.walls {
            guard let outline = outlines[wall.id], outline.count >= 3 else { continue }
            let baseY = wall.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            let hStart = wall.height ?? defaultWallHeight
            let hEnd = wall.heightAtEnd ?? hStart
            let topY = baseY + max(hStart, hEnd)
            let isArc = wall.arcExtent.map { abs($0) > 1e-9 } ?? false
            let isStraight = !isArc && outline.count == 4

            var openings: [WalkWallOpening] = []
            if isStraight {
                openings = matchingDoorOpenings(
                    wall: wall,
                    outline: outline,
                    baseY: baseY,
                    doors: doorPieces
                )
                for op in openings {
                    matchedDoorIds.insert(op.pieceId)
                }
            }

            wallSpecs.append(
                WalkWallSpec(
                    start: wall.start,
                    end: wall.end,
                    fullOutline: outline,
                    isStraight: isStraight,
                    minY: baseY,
                    maxY: topY,
                    openings: openings,
                    fullPolygon: WalkPolygonCollider(points: outline, minY: baseY, maxY: topY)
                )
            )
        }

        var furnitureColliders: [WalkFurnitureCollider] = []
        var doorColliders: [WalkDoorCollider] = []
        var interactiveKinds: [String: WalkInteractiveKind] = [:]

        for piece in snapshot.pieces where piece.visible {
            if piece.kind == .doorOrWindow {
                interactiveKinds[piece.id] = .doorOrWindow
                if !matchedDoorIds.contains(piece.id),
                   piece.width > 0, piece.depth > 0, piece.height > 0 {
                    let baseY = piece.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
                    doorColliders.append(
                        WalkDoorCollider(
                            pieceId: piece.id,
                            box: makeOBB(piece: piece, baseY: baseY)
                        )
                    )
                }
                continue
            } else if piece.kind == .light {
                interactiveKinds[piece.id] = .light
                continue
            }

            guard piece.kind == .furniture || piece.kind == .shelfUnit else { continue }
            guard piece.width > 0, piece.depth > 0, piece.height > 0 else { continue }

            let baseY = piece.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            furnitureColliders.append(makeOBB(piece: piece, baseY: baseY))
        }

        let levelsSorted = snapshot.levels
            .sorted { $0.elevation < $1.elevation }
            .map { WalkLevelFloor(id: $0.id, elevation: $0.elevation) }

        var roomFloors: [WalkRoomFloor] = []
        var roomCeilings: [WalkRoomCeiling] = []
        for room in snapshot.rooms where room.points.count >= 3 {
            let level = room.level.flatMap { levelsById[$0] }
            let floorY = level?.elevation ?? 0.0
            let ceilingY = floorY + (level?.height ?? defaultWallHeight)
            if room.floorVisible {
                roomFloors.append(WalkRoomFloor(points: room.points, elevation: floorY))
            }
            if room.ceilingVisible {
                roomCeilings.append(WalkRoomCeiling(points: room.points, elevation: ceilingY))
            }
        }

        let spawn = computeSpawnPosition(
            rooms: snapshot.rooms,
            outlines: outlines,
            pieces: snapshot.pieces,
            levelsById: levelsById,
            levelsSorted: levelsSorted,
            targetLevelId: targetLevelId
        )
        let spawnYaw = computeClearestYaw(
            at: spawn,
            wallSpecs: wallSpecs,
            furnitureColliders: furnitureColliders
        )

        return WalkCollisionWorld(
            wallSpecs: wallSpecs,
            furnitureColliders: furnitureColliders,
            doorColliders: doorColliders,
            levelsSorted: levelsSorted,
            roomFloors: roomFloors,
            roomCeilings: roomCeilings,
            interactiveKinds: interactiveKinds,
            spawnPosition: spawn,
            spawnYaw: spawnYaw
        )
    }

    private static func makeOBB(piece: HomePiece, baseY: Double) -> WalkFurnitureCollider {
        let minY = baseY + piece.elevation
        let maxY = minY + piece.height
        let cosA = cos(piece.angle)
        let sinA = sin(piece.angle)
        let halfW = piece.width * 0.5
        let halfD = piece.depth * 0.5
        let extX = abs(cosA) * halfW + abs(sinA) * halfD
        let extZ = abs(sinA) * halfW + abs(cosA) * halfD
        return WalkFurnitureCollider(
            center: PlanPoint(x: piece.x, y: piece.y),
            uX: PlanPoint(x: cosA, y: sinA),
            uZ: PlanPoint(x: -sinA, y: cosA),
            halfW: halfW,
            halfD: halfD,
            minX: piece.x - extX,
            maxX: piece.x + extX,
            minZ: piece.y - extZ,
            maxZ: piece.y + extZ,
            minY: minY,
            maxY: maxY
        )
    }

    func activeWallPolygons(openDoorIds: Set<String>) -> [WalkPolygonCollider] {
        var result: [WalkPolygonCollider] = []
        result.reserveCapacity(wallSpecs.count)

        for spec in wallSpecs {
            let activeOpenings = spec.openings.filter { openDoorIds.contains($0.pieceId) }
            if !spec.isStraight || activeOpenings.isEmpty {
                result.append(spec.fullPolygon)
            } else {
                result.append(contentsOf: splitStraightWall(spec: spec, openings: activeOpenings))
            }
        }
        return result
    }

    func ceilingElevation(atX x: Double, z: Double, prevHeadY: Double, radius: Double) -> Double {
        let supportRadius = max(1.0, radius - 0.1)
        let rSq = supportRadius * supportRadius
        var lowest = Double.infinity

        for ceiling in roomCeilings {
            guard ceiling.elevation >= prevHeadY - 1.0 && ceiling.elevation < lowest else { continue }
            if Self.circleOverlapsPolygon(
                x: x,
                z: z,
                radius: supportRadius,
                radiusSq: rSq,
                points: ceiling.points,
                minX: ceiling.minX,
                maxX: ceiling.maxX,
                minZ: ceiling.minZ,
                maxZ: ceiling.maxZ
            ) {
                lowest = ceiling.elevation
            }
        }

        for box in furnitureColliders {
            guard box.minY >= prevHeadY - 1.0 && box.minY < lowest else { continue }
            if Self.circleOverlapsOBB(x: x, z: z, radius: supportRadius, radiusSq: rSq, box: box) {
                lowest = box.minY
            }
        }

        return lowest
    }

    func floorElevation(
        atX x: Double,
        z: Double,
        feetY: Double,
        stepHeight: Double,
        ceilingLimitY: Double,
        playerHeight: Double,
        radius: Double
    ) -> Double {
        let maxStepY = feetY + stepHeight
        let supportRadius = max(1.0, radius - 0.1)
        let rSq = supportRadius * supportRadius
        var bestY = levelsSorted.first?.elevation ?? 0.0

        for room in roomFloors {
            guard room.elevation > bestY && room.elevation <= maxStepY else { continue }
            guard room.elevation <= feetY + 1e-3 || room.elevation + playerHeight <= ceilingLimitY + 1e-3 else {
                continue
            }
            if Self.circleOverlapsPolygon(
                x: x,
                z: z,
                radius: supportRadius,
                radiusSq: rSq,
                points: room.points,
                minX: room.minX,
                maxX: room.maxX,
                minZ: room.minZ,
                maxZ: room.maxZ
            ) {
                bestY = room.elevation
            }
        }

        for box in furnitureColliders {
            guard box.maxY > bestY && box.maxY <= maxStepY else { continue }
            guard box.maxY <= feetY + 1e-3 || box.maxY + playerHeight <= ceilingLimitY + 1e-3 else {
                continue
            }
            if Self.circleOverlapsOBB(x: x, z: z, radius: supportRadius, radiusSq: rSq, box: box) {
                bestY = box.maxY
            }
        }

        return bestY
    }

    private static func circleOverlapsOBB(
        x: Double,
        z: Double,
        radius: Double,
        radiusSq: Double,
        box: WalkFurnitureCollider
    ) -> Bool {
        guard x >= box.minX - radius && x <= box.maxX + radius
            && z >= box.minZ - radius && z <= box.maxZ + radius else {
            return false
        }
        let dx = x - box.center.x
        let dz = z - box.center.y
        let lx = dx * box.uX.x + dz * box.uX.y
        let lz = dx * box.uZ.x + dz * box.uZ.y
        let cx = min(box.halfW, max(-box.halfW, lx))
        let cz = min(box.halfD, max(-box.halfD, lz))
        let rx = lx - cx
        let rz = lz - cz
        return (rx * rx + rz * rz) < radiusSq
    }

    private static func circleOverlapsPolygon(
        x: Double,
        z: Double,
        radius: Double,
        radiusSq: Double,
        points: [PlanPoint],
        minX: Double,
        maxX: Double,
        minZ: Double,
        maxZ: Double
    ) -> Bool {
        guard points.count >= 3 else { return false }
        guard x >= minX - radius && x <= maxX + radius
            && z >= minZ - radius && z <= maxZ + radius else {
            return false
        }
        if Polygon2D.contains(points, PlanPoint(x: x, y: z)) {
            return true
        }
        for i in 0..<points.count {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let abx = b.x - a.x
            let aby = b.y - a.y
            let lenSq = abx * abx + aby * aby
            let qx: Double
            let qy: Double
            if lenSq > 1e-9 {
                let t = min(1.0, max(0.0, ((x - a.x) * abx + (z - a.y) * aby) / lenSq))
                qx = a.x + abx * t
                qy = a.y + aby * t
            } else {
                qx = a.x
                qy = a.y
            }
            let dx = x - qx
            let dz = z - qy
            if (dx * dx + dz * dz) < radiusSq {
                return true
            }
        }
        return false
    }

    private static func computeSpawnPosition(
        rooms: [HomeRoom],
        outlines: [String: [PlanPoint]],
        pieces: [HomePiece],
        levelsById: [String: HomeLevel],
        levelsSorted: [WalkLevelFloor],
        targetLevelId: String?
    ) -> Vec3 {
        let validRooms = rooms.filter { $0.points.count >= 3 }
        let levelRooms: [HomeRoom]
        if let targetLevelId {
            let matching = validRooms.filter { $0.level == targetLevelId }
            levelRooms = matching.isEmpty ? validRooms : matching
        } else if let firstLevelId = levelsSorted.first?.id {
            let matching = validRooms.filter { $0.level == firstLevelId || $0.level == nil }
            levelRooms = matching.isEmpty ? validRooms : matching
        } else {
            levelRooms = validRooms
        }

        var largestRoom: HomeRoom?
        var maxArea = 0.0
        for room in levelRooms {
            let area = Polygon2D.area(room.points)
            if area > maxArea {
                maxArea = area
                largestRoom = room
            }
        }

        if let room = largestRoom, let centroid = polygonCentroid(room.points) {
            let y = room.level.flatMap { levelsById[$0]?.elevation } ?? (levelsSorted.first?.elevation ?? 0.0)
            return Vec3(x: centroid.x, y: y, z: centroid.y)
        }

        var minX = Double.infinity
        var minY = Double.infinity
        var maxX = -Double.infinity
        var maxY = -Double.infinity
        var hasPoint = false

        for pts in outlines.values {
            for p in pts {
                hasPoint = true
                if p.x < minX { minX = p.x }
                if p.y < minY { minY = p.y }
                if p.x > maxX { maxX = p.x }
                if p.y > maxY { maxY = p.y }
            }
        }
        for piece in pieces {
            hasPoint = true
            if piece.x < minX { minX = piece.x }
            if piece.y < minY { minY = piece.y }
            if piece.x > maxX { maxX = piece.x }
            if piece.y > maxY { maxY = piece.y }
        }

        let startY = targetLevelId.flatMap { levelsById[$0]?.elevation }
            ?? levelsSorted.first?.elevation
            ?? 0.0
        if hasPoint {
            return Vec3(x: (minX + maxX) * 0.5, y: startY, z: (minY + maxY) * 0.5)
        }
        return Vec3(x: 0, y: startY, z: 0)
    }

    /// Casts 8 horizontal rays around `spawn` and returns the yaw facing the longest unobstructed distance.
    private static func computeClearestYaw(
        at spawn: Vec3,
        wallSpecs: [WalkWallSpec],
        furnitureColliders: [WalkFurnitureCollider]
    ) -> Double {
        let bodyLow = spawn.y + 20.0
        let bodyHigh = spawn.y + 170.0
        let maxRay = 10_000.0

        var segments: [(PlanPoint, PlanPoint)] = []
        for spec in wallSpecs where spec.maxY > bodyLow && spec.minY < bodyHigh {
            let pts = spec.fullOutline
            guard pts.count >= 2 else { continue }
            for i in 0..<pts.count {
                segments.append((pts[i], pts[(i + 1) % pts.count]))
            }
        }
        for box in furnitureColliders where box.maxY > bodyLow && box.minY < bodyHigh {
            let c = box.center
            let ux = box.uX
            let uz = box.uZ
            let hw = box.halfW
            let hd = box.halfD
            let corners = [
                PlanPoint(x: c.x - ux.x * hw - uz.x * hd, y: c.y - ux.y * hw - uz.y * hd),
                PlanPoint(x: c.x + ux.x * hw - uz.x * hd, y: c.y + ux.y * hw - uz.y * hd),
                PlanPoint(x: c.x + ux.x * hw + uz.x * hd, y: c.y + ux.y * hw + uz.y * hd),
                PlanPoint(x: c.x - ux.x * hw + uz.x * hd, y: c.y - ux.y * hw + uz.y * hd),
            ]
            for i in 0..<4 {
                segments.append((corners[i], corners[(i + 1) % 4]))
            }
        }

        let origin = PlanPoint(x: spawn.x, y: spawn.z)
        var bestDist = -1.0
        var bestDir = (dx: 1.0, dz: 0.0)

        for i in 0..<8 {
            let theta = Double(i) * .pi / 4.0
            let dx = cos(theta)
            let dz = sin(theta)
            var minHit = maxRay

            for (a, b) in segments {
                let v1x = origin.x - a.x
                let v1y = origin.y - a.y
                let v2x = b.x - a.x
                let v2y = b.y - a.y
                let denom = dx * v2y - dz * v2x
                guard abs(denom) > 1e-9 else { continue }
                let t = (v2x * v1y - v2y * v1x) / denom
                let u = (-v1x * dz + v1y * dx) / denom
                if t > 1e-3 && u >= 0.0 && u <= 1.0 && t < minHit {
                    minHit = t
                }
            }

            if minHit > bestDist {
                bestDist = minHit
                bestDir = (dx, dz)
            }
        }

        return atan2(-bestDir.dx, -bestDir.dz)
    }

    private static func polygonCentroid(_ points: [PlanPoint]) -> PlanPoint? {
        guard points.count >= 3 else { return nil }
        var twiceArea = 0.0
        var cx = 0.0
        var cy = 0.0
        for i in 0..<points.count {
            let p0 = points[i]
            let p1 = points[(i + 1) % points.count]
            let cross = p0.x * p1.y - p1.x * p0.y
            twiceArea += cross
            cx += (p0.x + p1.x) * cross
            cy += (p0.y + p1.y) * cross
        }
        if abs(twiceArea) > 1e-5 {
            let candidate = PlanPoint(x: cx / (3.0 * twiceArea), y: cy / (3.0 * twiceArea))
            if Polygon2D.contains(points, candidate) {
                return candidate
            }
        }
        let inv = 1.0 / Double(points.count)
        let avgX = points.reduce(0.0) { $0 + $1.x } * inv
        let avgY = points.reduce(0.0) { $0 + $1.y } * inv
        return PlanPoint(x: avgX, y: avgY)
    }

    private static func pieceFootprint(_ piece: HomePiece) -> [PlanPoint] {
        let cosA = cos(piece.angle)
        let sinA = sin(piece.angle)
        let hw = piece.width * 0.5
        let hd = piece.depth * 0.5
        let corners = [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
        return corners.map { (lx, lz) in
            PlanPoint(
                x: piece.x + lx * cosA - lz * sinA,
                y: piece.y + lx * sinA + lz * cosA
            )
        }
    }

    private static func matchingDoorOpenings(
        wall: HomeWall,
        outline: [PlanPoint],
        baseY: Double,
        doors: [HomePiece]
    ) -> [WalkWallOpening] {
        let dx = wall.end.x - wall.start.x
        let dy = wall.end.y - wall.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return [] }

        let ux = dx / length
        let uy = dy / length
        let wallAngle = atan2(dy, dx)
        let maxAngleDiff = 5.0 * .pi / 180.0 + 1e-9

        var matched: [WalkWallOpening] = []
        for piece in doors where piece.level == wall.level {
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
            if sMax > sMin + 1e-3 {
                let opMinY = baseY + max(0.0, piece.elevation)
                let opMaxY = opMinY + piece.height
                matched.append(
                    WalkWallOpening(
                        pieceId: piece.id,
                        s0: sMin,
                        s1: sMax,
                        minY: opMinY,
                        maxY: opMaxY
                    )
                )
            }
        }
        return matched
    }

    private static func convexPolygonsIntersect(_ a: [PlanPoint], _ b: [PlanPoint]) -> Bool {
        func hasSeparatingAxis(poly: [PlanPoint], other: [PlanPoint]) -> Bool {
            for i in 0..<poly.count {
                let p0 = poly[i]
                let p1 = poly[(i + 1) % poly.count]
                let nx = -(p1.y - p0.y)
                let ny = p1.x - p0.x
                var minA = Double.infinity, maxA = -Double.infinity
                for p in poly {
                    let proj = p.x * nx + p.y * ny
                    if proj < minA { minA = proj }
                    if proj > maxA { maxA = proj }
                }
                var minB = Double.infinity, maxB = -Double.infinity
                for p in other {
                    let proj = p.x * nx + p.y * ny
                    if proj < minB { minB = proj }
                    if proj > maxB { maxB = proj }
                }
                if maxA < minB - 1e-6 || maxB < minA - 1e-6 {
                    return true
                }
            }
            return false
        }
        return !hasSeparatingAxis(poly: a, other: b) && !hasSeparatingAxis(poly: b, other: a)
    }

    private func splitStraightWall(spec: WalkWallSpec, openings: [WalkWallOpening]) -> [WalkPolygonCollider] {
        let dx = spec.end.x - spec.start.x
        let dy = spec.end.y - spec.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return [spec.fullPolygon] }
        let ux = dx / length
        let uy = dy / length

        let l0 = spec.fullOutline[0]
        let l1 = spec.fullOutline[1]
        let r1 = spec.fullOutline[2]
        let r0 = spec.fullOutline[3]

        let sL0 = (l0.x - spec.start.x) * ux + (l0.y - spec.start.y) * uy
        let sL1 = (l1.x - spec.start.x) * ux + (l1.y - spec.start.y) * uy
        let sR0 = (r0.x - spec.start.x) * ux + (r0.y - spec.start.y) * uy
        let sR1 = (r1.x - spec.start.x) * ux + (r1.y - spec.start.y) * uy

        let sMin = min(sL0, sR0)
        let sMax = max(sL1, sR1)
        let perpL = PlanPoint(x: (l0.x - spec.start.x) - ux * sL0, y: (l0.y - spec.start.y) - uy * sL0)
        let perpR = PlanPoint(x: (r0.x - spec.start.x) - ux * sR0, y: (r0.y - spec.start.y) - uy * sR0)

        var cuts: [Double] = [sMin, sMax]
        for op in openings {
            let c0 = min(sMax, max(sMin, op.s0))
            let c1 = min(sMax, max(sMin, op.s1))
            if c1 - c0 > 1e-3 {
                cuts.append(c0)
                cuts.append(c1)
            }
        }
        cuts.sort()

        var uniqueCuts: [Double] = []
        for s in cuts {
            if let last = uniqueCuts.last, abs(s - last) <= 1e-3 {
                continue
            }
            uniqueCuts.append(s)
        }
        guard uniqueCuts.count >= 2 else { return [spec.fullPolygon] }

        var result: [WalkPolygonCollider] = []
        for i in 0..<(uniqueCuts.count - 1) {
            let a = uniqueCuts[i]
            let b = uniqueCuts[i + 1]
            guard b - a > 1e-3 else { continue }
            let midS = 0.5 * (a + b)

            var yBands: [(Double, Double)] = [(spec.minY, spec.maxY)]
            for op in openings where op.s0 <= midS && op.s1 >= midS {
                var next: [(Double, Double)] = []
                for (y0, y1) in yBands {
                    if op.maxY <= y0 + 1e-3 || op.minY >= y1 - 1e-3 {
                        next.append((y0, y1))
                    } else {
                        if op.minY > y0 + 1e-3 {
                            next.append((y0, op.minY))
                        }
                        if op.maxY < y1 - 1e-3 {
                            next.append((op.maxY, y1))
                        }
                    }
                }
                yBands = next
            }

            guard !yBands.isEmpty else { continue }
            let pL0 = abs(a - sMin) < 1e-4 ? l0 : PlanPoint(x: spec.start.x + ux * a + perpL.x, y: spec.start.y + uy * a + perpL.y)
            let pR0 = abs(a - sMin) < 1e-4 ? r0 : PlanPoint(x: spec.start.x + ux * a + perpR.x, y: spec.start.y + uy * a + perpR.y)
            let pL1 = abs(b - sMax) < 1e-4 ? l1 : PlanPoint(x: spec.start.x + ux * b + perpL.x, y: spec.start.y + uy * b + perpL.y)
            let pR1 = abs(b - sMax) < 1e-4 ? r1 : PlanPoint(x: spec.start.x + ux * b + perpR.x, y: spec.start.y + uy * b + perpR.y)
            let pts = [pL0, pL1, pR1, pR0]
            for (y0, y1) in yBands where y1 - y0 > 1e-3 {
                result.append(WalkPolygonCollider(points: pts, minY: y0, maxY: y1))
            }
        }
        return result
    }
}

/// Thread-safe first-person movement, collision, flight, and gravity solver.
final class WalkSimulation: @unchecked Sendable {
    static let defaultWalkSpeed: Double = 140.0
    static let defaultSprintMultiplier: Double = 1.8
    static let defaultFlySpeed: Double = 300.0
    static let flyVerticalMultiplier: Double = 0.75
    static let defaultStepHeight: Double = 45.0
    static let defaultJumpHeight: Double = 110.0
    static let eyeHeight: Double = 165.0
    static let playerHeight: Double = 171.0
    static let playerRadius: Double = 25.0
    static let gravity: Double = 980.0
    static let maxPitch: Double = 85.0 * .pi / 180.0
    static let baseMouseSensitivity: Double = 0.0011
    static let baseFieldOfView: Double = 65.0
    static let sprintFieldOfViewBoost: Double = 8.0
    static let sprintFieldOfViewDuration: Double = 0.2

    private let lock = NSLock()
    private var world: WalkCollisionWorld = .empty
    private var wallPolygons: [WalkPolygonCollider] = []
    private var openDoorIds: Set<String> = []

    private var walkSpeed: Double = defaultWalkSpeed
    private var walkSprintMultiplier: Double = defaultSprintMultiplier
    private var flyEnabled: Bool = true
    private var flySpeed: Double = defaultFlySpeed
    private var stepHeight: Double = defaultStepHeight
    private var jumpHeight: Double = defaultJumpHeight
    private var mouseSensitivityFactor: Double = 0.45
    private var invertMouseY: Bool = false

    private var pressedKeys: Set<UInt16> = []
    private var isShiftHeld: Bool = false
    private var isControlHeld: Bool = false
    private var doubleTapSprintActive: Bool = false
    private var isFlying: Bool = false
    private var sprintFovFactor: Double = 0.0

    private var pos = Vec3(x: 0, y: 0, z: 0)
    private var verticalVelocity: Double = 0
    private var isGrounded: Bool = true
    private var lastGroundedY: Double = 0
    private var yaw: Double = -.pi * 0.5
    private var pitch: Double = 0
    private var lastTime: TimeInterval?
    private var hasInitializedSpawn: Bool = false

    func setPreferences(
        walkSpeed: Double,
        walkSprintMultiplier: Double = defaultSprintMultiplier,
        flyEnabled: Bool = true,
        flySpeed: Double = defaultFlySpeed,
        stepHeight: Double = defaultStepHeight,
        jumpHeight: Double = defaultJumpHeight,
        mouseLookSensitivity: Double,
        invertMouseLookY: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        self.walkSpeed = max(10.0, walkSpeed)
        self.walkSprintMultiplier = max(1.0, walkSprintMultiplier)
        self.flyEnabled = flyEnabled
        self.flySpeed = max(10.0, flySpeed)
        self.stepHeight = max(0.0, stepHeight)
        self.jumpHeight = max(0.0, jumpHeight)
        self.mouseSensitivityFactor = max(0.05, mouseLookSensitivity)
        self.invertMouseY = invertMouseLookY
        if !flyEnabled && isFlying {
            isFlying = false
            verticalVelocity = 0
            lastGroundedY = pos.y
        }
    }

    func resetTime() {
        lock.lock()
        defer { lock.unlock() }
        lastTime = nil
    }

    func updateWorld(_ newWorld: WalkCollisionWorld, resetSpawn: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        world = newWorld
        wallPolygons = newWorld.activeWallPolygons(openDoorIds: openDoorIds)
        if !hasInitializedSpawn || resetSpawn {
            pos = newWorld.spawnPosition
            yaw = newWorld.spawnYaw
            pitch = 0
            verticalVelocity = 0
            isGrounded = true
            isFlying = false
            lastGroundedY = pos.y
            sprintFovFactor = 0.0
            hasInitializedSpawn = true
        }
    }

    func setOpenDoors(_ openIds: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        openDoorIds = openIds
        wallPolygons = world.activeWallPolygons(openDoorIds: openIds)
    }

    func setKeys(_ keys: Set<UInt16>, isRunning: Bool) {
        lock.lock()
        defer { lock.unlock() }
        self.pressedKeys = keys
        self.isShiftHeld = isRunning
        self.doubleTapSprintActive = isRunning && keys.contains(WalkKeyCode.forward)
    }

    func setInputState(
        keys: Set<UInt16>,
        isShiftHeld: Bool,
        isControlHeld: Bool,
        doubleTapSprint: Bool
    ) {
        lock.lock()
        defer { lock.unlock() }
        self.pressedKeys = keys
        self.isShiftHeld = isShiftHeld
        self.isControlHeld = isControlHeld
        self.doubleTapSprintActive = doubleTapSprint && keys.contains(WalkKeyCode.forward)
    }

    func toggleFlying() {
        lock.lock()
        defer { lock.unlock() }
        guard flyEnabled else {
            isFlying = false
            return
        }
        isFlying.toggle()
        verticalVelocity = 0
        if isFlying {
            isGrounded = false
        } else {
            lastGroundedY = pos.y
        }
    }

    func applyMouseDelta(
        dx: Double,
        dy: Double,
        sensitivity: Double? = nil,
        invertY: Bool? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        let factor = max(0.05, sensitivity ?? mouseSensitivityFactor)
        let sens = Self.baseMouseSensitivity * factor
        let ySign = (invertY ?? invertMouseY) ? 1.0 : -1.0
        yaw -= dx * sens
        pitch = min(Self.maxPitch, max(-Self.maxPitch, pitch + ySign * dy * sens))
    }

    func interactiveKind(for elementId: String) -> WalkInteractiveKind? {
        lock.lock()
        defer { lock.unlock() }
        return world.interactiveKinds[elementId]
    }

    func interactiveKeys() -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(world.interactiveKinds.keys)
    }

    func currentEyeAndForward() -> (eye: Vec3, forward: Vec3) {
        lock.lock()
        defer { lock.unlock() }
        let eye = Vec3(x: pos.x, y: pos.y + Self.eyeHeight, z: pos.z)
        let cosPitch = cos(pitch)
        let forward = Vec3(x: -cosPitch * sin(yaw), y: sin(pitch), z: -cosPitch * cos(yaw))
        return (eye, forward)
    }

    func step(at time: TimeInterval) -> WalkFrameState {
        lock.lock()
        defer { lock.unlock() }

        let dt: Double
        if let prev = lastTime {
            dt = min(max(time - prev, 0.0), 0.05)
        } else {
            dt = 0.0
        }
        lastTime = time

        let forwardInput = (pressedKeys.contains(WalkKeyCode.forward) ? 1.0 : 0.0)
            - (pressedKeys.contains(WalkKeyCode.backward) ? 1.0 : 0.0)
        let rightInput = (pressedKeys.contains(WalkKeyCode.right) ? 1.0 : 0.0)
            - (pressedKeys.contains(WalkKeyCode.left) ? 1.0 : 0.0)
        let movingForward = forwardInput > 0
        let isSprinting = movingForward && (isShiftHeld || doubleTapSprintActive)

        let targetFovFactor = isSprinting ? 1.0 : 0.0
        if dt > 0 {
            let delta = dt / Self.sprintFieldOfViewDuration
            if sprintFovFactor < targetFovFactor {
                sprintFovFactor = min(targetFovFactor, sprintFovFactor + delta)
            } else if sprintFovFactor > targetFovFactor {
                sprintFovFactor = max(targetFovFactor, sprintFovFactor - delta)
            }
        }
        let easedFov = sprintFovFactor * sprintFovFactor * (3.0 - 2.0 * sprintFovFactor)
        let fieldOfView = Self.baseFieldOfView + Self.sprintFieldOfViewBoost * easedFov

        let fwdX = -sin(yaw)
        let fwdZ = -cos(yaw)
        let rightX = cos(yaw)
        let rightZ = -sin(yaw)

        var dirX = fwdX * forwardInput + rightX * rightInput
        var dirZ = fwdZ * forwardInput + rightZ * rightInput
        let dirLen = hypot(dirX, dirZ)
        if dirLen > 1e-6 && dt > 0 {
            dirX /= dirLen
            dirZ /= dirLen
            let baseSpeed = isFlying ? flySpeed : walkSpeed
            let speed = isSprinting ? (baseSpeed * walkSprintMultiplier) : baseSpeed
            let totalDx = dirX * speed * dt
            let totalDz = dirZ * speed * dt
            let moveDist = hypot(totalDx, totalDz)
            let steps = max(1, Int(ceil(moveDist / 4.0)))
            let stepDx = totalDx / Double(steps)
            let stepDz = totalDz / Double(steps)
            let startX = pos.x
            let startZ = pos.z

            for _ in 0..<steps {
                pos.x += stepDx
                pos.z += stepDz
                resolveHorizontalCollisions()
            }

            let netMove = hypot(pos.x - startX, pos.z - startZ)
            if moveDist > 1e-3 && netMove < min(0.005, moveDist * 0.05) {
                pos.x = startX
                pos.z = startZ
            }
        }

        let prevHeadY = pos.y + Self.playerHeight
        let ceilingY = world.ceilingElevation(
            atX: pos.x,
            z: pos.z,
            prevHeadY: prevHeadY,
            radius: Self.playerRadius
        )
        let floorY = world.floorElevation(
            atX: pos.x,
            z: pos.z,
            feetY: pos.y,
            stepHeight: stepHeight,
            ceilingLimitY: ceilingY,
            playerHeight: Self.playerHeight,
            radius: Self.playerRadius
        )

        if isFlying {
            let flyUp = pressedKeys.contains(WalkKeyCode.jump)
            let flyDown = isControlHeld
            let flyDir = (flyUp ? 1.0 : 0.0) - (flyDown ? 1.0 : 0.0)
            verticalVelocity = flyDir * flySpeed * Self.flyVerticalMultiplier
            pos.y += verticalVelocity * dt

            if pos.y + Self.playerHeight > ceilingY {
                pos.y = max(floorY, ceilingY - Self.playerHeight)
                verticalVelocity = 0
            }

            if pos.y <= floorY {
                pos.y = floorY
                verticalVelocity = 0
                if flyDir < 0 {
                    isFlying = false
                    isGrounded = true
                    lastGroundedY = pos.y
                }
            } else {
                isGrounded = false
            }
        } else {
            if dt > 0 && pressedKeys.contains(WalkKeyCode.jump) && isGrounded {
                verticalVelocity = sqrt(2.0 * Self.gravity * jumpHeight)
                isGrounded = false
                lastGroundedY = pos.y
            }
            verticalVelocity -= Self.gravity * dt
            pos.y += verticalVelocity * dt

            if pos.y + Self.playerHeight > ceilingY {
                pos.y = max(floorY, ceilingY - Self.playerHeight)
                if verticalVelocity > 0 {
                    verticalVelocity = 0
                }
            }

            if pos.y <= floorY {
                pos.y = floorY
                verticalVelocity = 0
                isGrounded = true
                lastGroundedY = pos.y
            } else if pos.y > floorY + 0.5 {
                isGrounded = false
            }
        }

        let eye = Vec3(x: pos.x, y: pos.y + Self.eyeHeight, z: pos.z)
        let cosPitch = cos(pitch)
        let forward = Vec3(x: -cosPitch * sin(yaw), y: sin(pitch), z: -cosPitch * cos(yaw))

        return WalkFrameState(
            feetPosition: pos,
            eyePosition: eye,
            yaw: yaw,
            pitch: pitch,
            forward: forward,
            fieldOfView: fieldOfView,
            isFlying: isFlying,
            isSprinting: isSprinting
        )
    }

    private func resolveHorizontalCollisions() {
        let r = Self.playerRadius
        let rSq = r * r
        let feetY = pos.y
        let headY = pos.y + Self.playerHeight
        let maxStepY = feetY + stepHeight
        let ceilingAtPos = world.ceilingElevation(
            atX: pos.x,
            z: pos.z,
            prevHeadY: headY,
            radius: r
        )

        for _ in 0..<10 {
            let beforeX = pos.x
            let beforeZ = pos.z

            for poly in wallPolygons {
                guard poly.minY < headY else { continue }
                if isFlying {
                    guard poly.maxY > feetY else { continue }
                } else {
                    guard poly.maxY > feetY || (!isGrounded && lastGroundedY < poly.maxY) else { continue }
                }
                guard pos.x >= poly.minX - r && pos.x <= poly.maxX + r
                    && pos.z >= poly.minZ - r && pos.z <= poly.maxZ + r else { continue }
                pushOutOfPolygon(poly.points, radius: r, radiusSq: rSq)
            }

            for door in world.doorColliders where !openDoorIds.contains(door.pieceId) {
                let box = door.box
                guard box.minY < headY else { continue }
                if isFlying {
                    guard box.maxY > feetY else { continue }
                } else {
                    guard box.maxY > feetY || (!isGrounded && lastGroundedY < box.maxY) else { continue }
                }
                guard pos.x >= box.minX - r && pos.x <= box.maxX + r
                    && pos.z >= box.minZ - r && pos.z <= box.maxZ + r else { continue }
                pushOutOfOBB(box, radius: r, radiusSq: rSq)
            }

            for box in world.furnitureColliders {
                guard box.minY < headY else { continue }
                let blocksByHeight = box.maxY > maxStepY
                let blocksByHeadroom = box.maxY > feetY && (box.maxY + Self.playerHeight > ceilingAtPos + 1e-3)
                guard blocksByHeight || blocksByHeadroom else { continue }
                guard pos.x >= box.minX - r && pos.x <= box.maxX + r
                    && pos.z >= box.minZ - r && pos.z <= box.maxZ + r else { continue }
                pushOutOfOBB(box, radius: r, radiusSq: rSq)
            }

            if abs(pos.x - beforeX) < 1e-5 && abs(pos.z - beforeZ) < 1e-5 {
                break
            }
        }
    }

    private func pushOutOfOBB(_ box: WalkFurnitureCollider, radius: Double, radiusSq: Double) {
        let dx = pos.x - box.center.x
        let dz = pos.z - box.center.y
        let lx = dx * box.uX.x + dz * box.uX.y
        let lz = dx * box.uZ.x + dz * box.uZ.y

        let cx = min(box.halfW, max(-box.halfW, lx))
        let cz = min(box.halfD, max(-box.halfD, lz))
        let rx = lx - cx
        let rz = lz - cz
        let distSq = rx * rx + rz * rz

        guard distSq < radiusSq else { return }

        if distSq > 1e-9 {
            let dist = sqrt(distSq)
            let push = (radius - dist) / dist
            let px = rx * push
            let pz = rz * push
            pos.x += box.uX.x * px + box.uZ.x * pz
            pos.z += box.uX.y * px + box.uZ.y * pz
        } else {
            let penX = box.halfW - abs(lx)
            let penZ = box.halfD - abs(lz)
            if penX < penZ {
                let sign = lx >= 0 ? 1.0 : -1.0
                let push = sign * (penX + radius)
                pos.x += box.uX.x * push
                pos.z += box.uX.y * push
            } else {
                let sign = lz >= 0 ? 1.0 : -1.0
                let push = sign * (penZ + radius)
                pos.x += box.uZ.x * push
                pos.z += box.uZ.y * push
            }
        }
    }

    private func pushOutOfPolygon(_ points: [PlanPoint], radius: Double, radiusSq: Double) {
        guard points.count >= 3 else { return }
        var bestDistSq = Double.infinity
        var closest = PlanPoint(x: 0, y: 0)
        var bestEdge = (PlanPoint(x: 0, y: 0), PlanPoint(x: 0, y: 0))

        for i in 0..<points.count {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let abx = b.x - a.x
            let aby = b.y - a.y
            let lenSq = abx * abx + aby * aby
            let q: PlanPoint
            if lenSq > 1e-9 {
                let t = min(1.0, max(0.0, ((pos.x - a.x) * abx + (pos.z - a.y) * aby) / lenSq))
                q = PlanPoint(x: a.x + abx * t, y: a.y + aby * t)
            } else {
                q = a
            }
            let ddx = pos.x - q.x
            let ddz = pos.z - q.y
            let dSq = ddx * ddx + ddz * ddz
            if dSq < bestDistSq {
                bestDistSq = dSq
                closest = q
                bestEdge = (a, b)
            }
        }

        let inside = Polygon2D.contains(points, PlanPoint(x: pos.x, y: pos.z))
        if inside {
            let dist = sqrt(bestDistSq)
            if dist > 1e-6 {
                let nx = (closest.x - pos.x) / dist
                let nz = (closest.y - pos.z) / dist
                pos.x += nx * (dist + radius)
                pos.z += nz * (dist + radius)
            } else {
                pushAlongEdgeNormal(bestEdge.0, bestEdge.1, points: points, radius: radius)
            }
        } else if bestDistSq < radiusSq {
            if bestDistSq > 1e-9 {
                let dist = sqrt(bestDistSq)
                let push = (radius - dist) / dist
                pos.x += (pos.x - closest.x) * push
                pos.z += (pos.z - closest.y) * push
            } else {
                pushAlongEdgeNormal(bestEdge.0, bestEdge.1, points: points, radius: radius)
            }
        }
    }

    private func pushAlongEdgeNormal(
        _ a: PlanPoint,
        _ b: PlanPoint,
        points: [PlanPoint],
        radius: Double
    ) {
        let ex = b.x - a.x
        let ey = b.y - a.y
        let eLen = hypot(ex, ey)
        guard eLen > 1e-6 else { return }
        let n1 = PlanPoint(x: -ey / eLen, y: ex / eLen)
        let probe = PlanPoint(x: pos.x + n1.x * 0.5, y: pos.z + n1.y * 0.5)
        let sign = Polygon2D.contains(points, probe) ? -1.0 : 1.0
        pos.x += n1.x * sign * radius
        pos.z += n1.y * sign * radius
    }
}
#endif
