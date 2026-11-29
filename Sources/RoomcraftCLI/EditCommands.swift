import Foundation
import RoomcraftCore

enum EditCommands {
    static func run(_ command: String, _ args: [String]) {
        switch command {
        case "add-walls":
            runAddWalls(args)
        case "add-room-at":
            runAddRoomAt(args)
        case "delete":
            runDelete(args)
        case "duplicate":
            runDuplicate(args)
        case "group":
            runGroup(args)
        case "ungroup":
            runUngroup(args)
        case "move-piece-id":
            runMovePieceId(args)
        default:
            fail("unknown edit command: \(command)")
        }
    }

    private static func runAddWalls(_ args: [String]) {
        guard args.count >= 2 else {
            fail("usage: roomcraft add-walls <in.sh3d> <out.sh3d> [--closed] x1 y1 x2 y2 ...")
        }
        let inPath = args[0]
        let outPath = args[1]
        let closed = args.count >= 3 && args[2] == "--closed"
        let coordArgs = Array(args.dropFirst(closed ? 3 : 2))

        let minCoords = closed ? 6 : 4
        guard coordArgs.count >= minCoords, coordArgs.count % 2 == 0 else {
            fail("add-walls requires at least \(minCoords / 2) coordinate pairs")
        }

        var points: [PlanPoint] = []
        points.reserveCapacity(coordArgs.count / 2)
        for i in stride(from: 0, to: coordArgs.count, by: 2) {
            guard let x = Double(coordArgs[i]), x.isFinite,
                  let y = Double(coordArgs[i + 1]), y.isFinite else {
                fail("invalid coordinates: \(coordArgs[i]), \(coordArgs[i + 1])")
            }
            points.append(PlanPoint(x, y))
        }

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            let selectedLevel = doc.home.root.attribute("selectedLevel")
            let ids = try doc.home.addWalls(
                points: points,
                closed: closed,
                thickness: 10.0,
                height: nil,
                level: selectedLevel
            )
            try doc.save(to: URL(fileURLWithPath: outPath))
            print(ids.joined(separator: " "))
        } catch {
            fail("add-walls failed: \(error)")
        }
    }

    private static func runAddRoomAt(_ args: [String]) {
        guard args.count == 4 || args.count == 5 else {
            fail("usage: roomcraft add-room-at <in.sh3d> <out.sh3d> <x> <y> [name]")
        }
        let inPath = args[0]
        let outPath = args[1]
        guard let x = Double(args[2]), x.isFinite,
              let y = Double(args[3]), y.isFinite else {
            fail("invalid coordinates: \(args[2]), \(args[3])")
        }
        let name = args.count == 5 ? args[4] : nil

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            let snap = try doc.snapshot
            let selectedLevelId = doc.home.root.attribute("selectedLevel")
            let levelWalls = filterWallsForLevel(snap.walls, levelId: selectedLevelId, levels: snap.levels)
            let wallInputs = levelWalls.map { w in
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
            guard let poly = RoomDetection.roomPolygon(at: PlanPoint(x, y), walls: wallInputs) else {
                fail("no closed room found at (\(x), \(y))")
            }
            let id = try doc.home.addRoom(points: poly, name: name, level: selectedLevelId)
            try doc.save(to: URL(fileURLWithPath: outPath))
            print(id)
        } catch {
            fail("add-room-at failed: \(error)")
        }
    }

    private static func runDelete(_ args: [String]) {
        guard args.count >= 3 else {
            fail("usage: roomcraft delete <in.sh3d> <out.sh3d> <id>...")
        }
        let inPath = args[0]
        let outPath = args[1]
        let ids = Array(args.dropFirst(2))

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            try doc.home.deleteElements(ids)
            try doc.save(to: URL(fileURLWithPath: outPath))
        } catch {
            fail("delete failed: \(error)")
        }
    }

    private static func runDuplicate(_ args: [String]) {
        guard args.count >= 5 else {
            fail("usage: roomcraft duplicate <in.sh3d> <out.sh3d> <dx> <dy> <id>...")
        }
        let inPath = args[0]
        let outPath = args[1]
        guard let dx = Double(args[2]), dx.isFinite,
              let dy = Double(args[3]), dy.isFinite else {
            fail("invalid offset: \(args[2]), \(args[3])")
        }
        let ids = Array(args.dropFirst(4))

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            let newIds = try doc.home.duplicateElements(ids, dx: dx, dy: dy)
            try doc.save(to: URL(fileURLWithPath: outPath))
            print(newIds.joined(separator: " "))
        } catch {
            fail("duplicate failed: \(error)")
        }
    }

    private static func runGroup(_ args: [String]) {
        guard args.count >= 4 else {
            fail("usage: roomcraft group <in.sh3d> <out.sh3d> <name> <id>...")
        }
        let inPath = args[0]
        let outPath = args[1]
        let name = args[2]
        let ids = Array(args.dropFirst(3))

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            let groupId = try doc.home.groupPieces(ids, name: name)
            try doc.save(to: URL(fileURLWithPath: outPath))
            print(groupId)
        } catch {
            fail("group failed: \(error)")
        }
    }

    private static func runUngroup(_ args: [String]) {
        guard args.count == 3 else {
            fail("usage: roomcraft ungroup <in.sh3d> <out.sh3d> <groupId>")
        }
        let inPath = args[0]
        let outPath = args[1]
        let groupId = args[2]

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            let childIds = try doc.home.ungroupPieces(groupId)
            try doc.save(to: URL(fileURLWithPath: outPath))
            print(childIds.joined(separator: " "))
        } catch {
            fail("ungroup failed: \(error)")
        }
    }

    private static func runMovePieceId(_ args: [String]) {
        guard args.count == 5 || args.count == 6 else {
            fail("usage: roomcraft move-piece-id <in.sh3d> <out.sh3d> <id> <x> <y> [angleDeg]")
        }
        let inPath = args[0]
        let outPath = args[1]
        let id = args[2]
        guard let x = Double(args[3]), x.isFinite,
              let y = Double(args[4]), y.isFinite else {
            fail("invalid coordinates: \(args[3]), \(args[4])")
        }
        let angleRad: Double?
        if args.count == 6 {
            guard let deg = Double(args[5]), deg.isFinite else {
                fail("invalid angleDeg: \(args[5])")
            }
            angleRad = deg * .pi / 180.0
        } else {
            angleRad = nil
        }

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: inPath))
            try doc.home.movePiece(id: id, x: x, y: y, angle: angleRad)
            try doc.save(to: URL(fileURLWithPath: outPath))
        } catch {
            fail("move-piece-id failed: \(error)")
        }
    }

    private static func filterWallsForLevel(
        _ walls: [HomeWall],
        levelId: String?,
        levels: [HomeLevel]
    ) -> [HomeWall] {
        guard let levelId else {
            return levels.isEmpty ? walls : walls.filter { $0.level == nil }
        }
        guard let selected = levels.first(where: { $0.id == levelId }) else {
            return walls.filter { $0.level == levelId }
        }
        let levelsById = Dictionary(uniqueKeysWithValues: levels.map { ($0.id, $0) })
        return walls.filter { wall in
            guard let wlId = wall.level else { return false }
            if wlId == levelId { return true }
            if let wl = levelsById[wlId] {
                return wl.elevation == selected.elevation && wl.elevationIndex < selected.elevationIndex
            }
            return false
        }
    }
}
