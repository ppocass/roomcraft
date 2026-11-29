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
}

struct WalkWallOpening: Sendable {
    var pieceId: String
    var s0: Double
    var s1: Double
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

struct WalkLevelFloor: Sendable {
    var id: String
    var elevation: Double
}

struct WalkRoomFloor: Sendable {
    var points: [PlanPoint]
    var elevation: Double
}

struct WalkCollisionWorld: Sendable {
    var wallSpecs: [WalkWallSpec]
    var furnitureColliders: [WalkFurnitureCollider]
    var levelsSorted: [WalkLevelFloor]
    var roomFloors: [WalkRoomFloor]
    var interactiveKinds: [String: WalkInteractiveKind]
    var spawnPosition: Vec3
    var spawnYaw: Double

    static let empty = WalkCollisionWorld(
        wallSpecs: [],
        furnitureColliders: [],
        levelsSorted: [],
        roomFloors: [],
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
                && $0.elevation <= 40.0
        }

        var wallSpecs: [WalkWallSpec] = []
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
                openings = matchingDoorOpenings(wall: wall, outline: outline, doors: doorPieces)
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
        var interactiveKinds: [String: WalkInteractiveKind] = [:]

        for piece in snapshot.pieces where piece.visible {
            if piece.kind == .doorOrWindow {
                interactiveKinds[piece.id] = .doorOrWindow
            } else if piece.kind == .light {
                interactiveKinds[piece.id] = .light
            }

            guard piece.kind == .furniture || piece.kind == .shelfUnit else { continue }
            guard piece.height > 40.0, piece.width > 0, piece.depth > 0 else { continue }

            let baseY = piece.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            let minY = baseY + piece.elevation
            let maxY = minY + piece.height
            let cosA = cos(piece.angle)
            let sinA = sin(piece.angle)
            let halfW = piece.width * 0.5
            let halfD = piece.depth * 0.5
            let extX = abs(cosA) * halfW + abs(sinA) * halfD
            let extZ = abs(sinA) * halfW + abs(cosA) * halfD

            furnitureColliders.append(
                WalkFurnitureCollider(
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
            )
        }

        let levelsSorted = snapshot.levels
            .sorted { $0.elevation < $1.elevation }
            .map { WalkLevelFloor(id: $0.id, elevation: $0.elevation) }

        let roomFloors = snapshot.rooms.compactMap { room -> WalkRoomFloor? in
            guard room.points.count >= 3 else { return nil }
            let elev = room.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
            return WalkRoomFloor(points: room.points, elevation: elev)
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
            levelsSorted: levelsSorted,
            roomFloors: roomFloors,
            interactiveKinds: interactiveKinds,
            spawnPosition: spawn,
            spawnYaw: spawnYaw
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

    func floorElevation(atX x: Double, z: Double, feetY: Double) -> Double {
        let p = PlanPoint(x: x, y: z)
        var bestRoomElev: Double?
        var bestDist = Double.infinity
        for room in roomFloors where room.elevation <= feetY + 45.0 {
            if Polygon2D.contains(room.points, p) {
                let d = abs(feetY - room.elevation)
                if d < bestDist {
                    bestDist = d
                    bestRoomElev = room.elevation
                }
            }
        }
        if let bestRoomElev {
            return bestRoomElev
        }
        if let level = levelsSorted.last(where: { $0.elevation <= feetY + 45.0 }) {
            return level.elevation
        }
        return levelsSorted.first?.elevation ?? 0.0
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
                matched.append(WalkWallOpening(pieceId: piece.id, s0: sMin, s1: sMax))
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

        var intervals: [(Double, Double)] = [(sMin, sMax)]
        for op in openings.sorted(by: { $0.s0 < $1.s0 }) {
            var next: [(Double, Double)] = []
            for (a, b) in intervals {
                if op.s1 <= a + 1e-4 || op.s0 >= b - 1e-4 {
                    next.append((a, b))
                } else {
                    if op.s0 > a + 1e-3 {
                        next.append((a, op.s0))
                    }
                    if op.s1 < b - 1e-3 {
                        next.append((op.s1, b))
                    }
                }
            }
            intervals = next
        }

        return intervals.compactMap { a, b in
            guard b - a > 1e-3 else { return nil }
            let pL0 = abs(a - sMin) < 1e-4 ? l0 : PlanPoint(x: spec.start.x + ux * a + perpL.x, y: spec.start.y + uy * a + perpL.y)
            let pR0 = abs(a - sMin) < 1e-4 ? r0 : PlanPoint(x: spec.start.x + ux * a + perpR.x, y: spec.start.y + uy * a + perpR.y)
            let pL1 = abs(b - sMax) < 1e-4 ? l1 : PlanPoint(x: spec.start.x + ux * b + perpL.x, y: spec.start.y + uy * b + perpL.y)
            let pR1 = abs(b - sMax) < 1e-4 ? r1 : PlanPoint(x: spec.start.x + ux * b + perpR.x, y: spec.start.y + uy * b + perpR.y)
            return WalkPolygonCollider(points: [pL0, pL1, pR1, pR0], minY: spec.minY, maxY: spec.maxY)
        }
    }
}

/// Thread-safe first-person movement, collision, and gravity solver.
final class WalkSimulation: @unchecked Sendable {
    static let defaultWalkSpeed: Double = 140.0
    static let runMultiplier: Double = 2.2
    static let eyeHeight: Double = 165.0
    static let playerRadius: Double = 25.0
    static let gravity: Double = 980.0
    static let jumpVelocity: Double = 350.0
    static let maxPitch: Double = 85.0 * .pi / 180.0
    static let baseMouseSensitivity: Double = 0.0028

    private let lock = NSLock()
    private var world: WalkCollisionWorld = .empty
    private var wallPolygons: [WalkPolygonCollider] = []
    private var openDoorIds: Set<String> = []

    private var walkSpeed: Double = defaultWalkSpeed
    private var mouseSensitivityFactor: Double = 1.0
    private var invertMouseY: Bool = false

    private var pressedKeys: Set<UInt16> = []
    private var isRunning: Bool = false

    private var pos = Vec3(x: 0, y: 0, z: 0)
    private var verticalVelocity: Double = 0
    private var isGrounded: Bool = true
    private var yaw: Double = -.pi * 0.5
    private var pitch: Double = 0
    private var lastTime: TimeInterval?
    private var hasInitializedSpawn: Bool = false

    func setPreferences(walkSpeed: Double, mouseLookSensitivity: Double, invertMouseLookY: Bool) {
        lock.lock()
        defer { lock.unlock() }
        self.walkSpeed = max(10.0, walkSpeed)
        self.mouseSensitivityFactor = max(0.05, mouseLookSensitivity)
        self.invertMouseY = invertMouseLookY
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
        self.isRunning = isRunning
    }

    func applyMouseDelta(dx: Double, dy: Double) {
        lock.lock()
        defer { lock.unlock() }
        let sens = Self.baseMouseSensitivity * mouseSensitivityFactor
        let ySign = invertMouseY ? 1.0 : -1.0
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

        let fwdX = -sin(yaw)
        let fwdZ = -cos(yaw)
        let rightX = cos(yaw)
        let rightZ = -sin(yaw)

        var dirX = fwdX * forwardInput + rightX * rightInput
        var dirZ = fwdZ * forwardInput + rightZ * rightInput
        let dirLen = hypot(dirX, dirZ)
        if dirLen > 1e-6 {
            dirX /= dirLen
            dirZ /= dirLen
            let speed = isRunning ? (walkSpeed * Self.runMultiplier) : walkSpeed
            let totalDx = dirX * speed * dt
            let totalDz = dirZ * speed * dt
            let moveDist = hypot(totalDx, totalDz)
            let steps = max(1, Int(ceil(moveDist / (Self.playerRadius * 0.5))))
            let stepDx = totalDx / Double(steps)
            let stepDz = totalDz / Double(steps)

            for _ in 0..<steps {
                pos.x += stepDx
                pos.z += stepDz
                resolveHorizontalCollisions()
            }
        }

        let floorY = world.floorElevation(atX: pos.x, z: pos.z, feetY: pos.y)
        if pressedKeys.contains(WalkKeyCode.jump) && isGrounded {
            verticalVelocity = Self.jumpVelocity
            isGrounded = false
        }
        verticalVelocity -= Self.gravity * dt
        pos.y += verticalVelocity * dt
        if pos.y <= floorY {
            pos.y = floorY
            verticalVelocity = 0
            isGrounded = true
        } else if pos.y > floorY + 0.5 {
            isGrounded = false
        }

        let eye = Vec3(x: pos.x, y: pos.y + Self.eyeHeight, z: pos.z)
        let cosPitch = cos(pitch)
        let forward = Vec3(x: -cosPitch * sin(yaw), y: sin(pitch), z: -cosPitch * cos(yaw))

        return WalkFrameState(
            feetPosition: pos,
            eyePosition: eye,
            yaw: yaw,
            pitch: pitch,
            forward: forward
        )
    }

    private func resolveHorizontalCollisions() {
        let r = Self.playerRadius
        let rSq = r * r
        let bodyLow = pos.y + 10.0
        let bodyHigh = pos.y + 170.0

        for _ in 0..<3 {
            for poly in wallPolygons {
                guard poly.maxY > bodyLow && poly.minY < bodyHigh else { continue }
                guard pos.x >= poly.minX - r && pos.x <= poly.maxX + r
                    && pos.z >= poly.minZ - r && pos.z <= poly.maxZ + r else { continue }
                pushOutOfPolygon(poly.points, radius: r, radiusSq: rSq)
            }

            for box in world.furnitureColliders {
                guard box.maxY > bodyLow && box.minY < bodyHigh else { continue }
                guard pos.x >= box.minX - r && pos.x <= box.maxX + r
                    && pos.z >= box.minZ - r && pos.z <= box.maxZ + r else { continue }
                pushOutOfOBB(box, radius: r, radiusSq: rSq)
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
                let ex = bestEdge.1.x - bestEdge.0.x
                let ey = bestEdge.1.y - bestEdge.0.y
                let eLen = hypot(ex, ey)
                if eLen > 1e-6 {
                    let n1 = PlanPoint(x: -ey / eLen, y: ex / eLen)
                    let probe = PlanPoint(x: pos.x + n1.x * 0.5, y: pos.z + n1.y * 0.5)
                    let sign = Polygon2D.contains(points, probe) ? -1.0 : 1.0
                    pos.x += n1.x * sign * radius
                    pos.z += n1.y * sign * radius
                }
            }
        } else if bestDistSq < radiusSq && bestDistSq > 1e-9 {
            let dist = sqrt(bestDistSq)
            let push = (radius - dist) / dist
            pos.x += (pos.x - closest.x) * push
            pos.z += (pos.z - closest.y) * push
        }
    }
}
#endif
