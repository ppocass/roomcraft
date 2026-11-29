import Foundation
import RoomcraftCore

enum HomeCommands {
    static func run(_ command: String, _ args: [String]) {
        switch command {
        case "summary":
            runSummary(args)
        case "resave":
            runResave(args)
        case "move-piece":
            runMovePiece(args)
        case "set-baseboard":
            runSetBaseboard(args)
        default:
            fail("unknown home command: \(command)")
        }
    }

    private static func runSummary(_ args: [String]) {
        guard args.count == 1 else {
            printSummaryError("usage: roomcraft summary <file.sh3d>")
        }
        do {
            let doc = try Sh3dDocument.open(url: URL(fileURLWithPath: args[0]))
            let snap = try doc.snapshot
            print(buildSummaryJSON(snap))
        } catch {
            printSummaryError(String(describing: error))
        }
    }

    private static func printSummaryError(_ message: String) -> Never {
        print("{\"ok\":false,\"error\":\(jsonString(message))}")
        exit(2)
    }

    private static func runResave(_ args: [String]) {
        guard args.count == 2 else {
            fail("usage: roomcraft resave <in.sh3d> <out.sh3d>")
        }
        do {
            let doc = try Sh3dDocument.open(url: URL(fileURLWithPath: args[0]))
            try doc.save(to: URL(fileURLWithPath: args[1]))
        } catch {
            fail("resave failed: \(error)")
        }
    }

    private static func runMovePiece(_ args: [String]) {
        guard args.count == 5 else {
            fail("usage: roomcraft move-piece <in.sh3d> <out.sh3d> <name> <x> <y>")
        }
        let name = args[2]
        guard let x = Double(args[3]), x.isFinite,
              let y = Double(args[4]), y.isFinite else {
            fail("invalid coordinates: \(args[3]), \(args[4])")
        }
        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: args[0]))
            let snap = try doc.snapshot
            guard let piece = snap.pieces.first(where: { $0.name == name }) else {
                fail("piece not found: \(name)")
            }
            try doc.home.movePiece(id: piece.id, x: x, y: y)
            try doc.save(to: URL(fileURLWithPath: args[1]))
        } catch {
            fail("move-piece failed: \(error)")
        }
    }

    private static func runSetBaseboard(_ args: [String]) {
        guard args.count == 7 else {
            fail("usage: roomcraft set-baseboard <in.sh3d> <out.sh3d> <wallIndex> <left|right> <height> <thickness> <RRGGBB>")
        }
        guard let wallIndex = Int(args[2]) else {
            fail("invalid wallIndex: \(args[2])")
        }
        guard let side = BaseboardSide(rawValue: args[3]) else {
            fail("invalid side (expected left or right): \(args[3])")
        }
        guard let height = Double(args[4]), height.isFinite,
              let thickness = Double(args[5]), thickness.isFinite else {
            fail("invalid baseboard dimensions: \(args[4]), \(args[5])")
        }
        let rawHex = args[6]
        guard rawHex.count == 6, let rgb = UInt32(rawHex, radix: 16) else {
            fail("invalid RRGGBB color: \(args[6])")
        }
        let color = 0xFF000000 | rgb

        do {
            var doc = try Sh3dDocument.open(url: URL(fileURLWithPath: args[0]))
            let snap = try doc.snapshot
            guard wallIndex >= 0 && wallIndex < snap.walls.count else {
                fail("wallIndex out of range: \(wallIndex)")
            }
            let wall = snap.walls[wallIndex]
            let existingTexture = (side == .left ? wall.leftBaseboard?.texture : wall.rightBaseboard?.texture) ?? false
            let bb = HomeBaseboard(thickness: thickness, height: height, color: color, texture: existingTexture)
            try doc.home.setBaseboard(wallId: wall.id, side: side, bb)
            try doc.save(to: URL(fileURLWithPath: args[1]))
        } catch {
            fail("set-baseboard failed: \(error)")
        }
    }

    private static func buildSummaryJSON(_ snap: HomeSnapshot) -> String {
        let levelNames = Dictionary(uniqueKeysWithValues: snap.levels.map { ($0.id, $0.name) })
        let doorOrWindowCount = snap.pieces.filter { $0.kind == .doorOrWindow }.count

        let wallsJSON = snap.walls.map { wall -> String in
            let resolvedHeight = wall.height ?? snap.wallHeight ?? 250.0
            let levelName = wall.level.flatMap { levelNames[$0] }
            return "{"
                + "\"xStart\":\(jsonNumber(wall.start.x)),"
                + "\"yStart\":\(jsonNumber(wall.start.y)),"
                + "\"xEnd\":\(jsonNumber(wall.end.x)),"
                + "\"yEnd\":\(jsonNumber(wall.end.y)),"
                + "\"thickness\":\(jsonNumber(wall.thickness)),"
                + "\"height\":\(jsonNumber(resolvedHeight)),"
                + "\"level\":\(jsonOptionalString(levelName))"
                + "}"
        }.joined(separator: ",")

        let roomsJSON = snap.rooms.map { room -> String in
            let ptsJSON = room.points.map { "[\(jsonNumber($0.x)),\(jsonNumber($0.y))]" }.joined(separator: ",")
            return "{"
                + "\"name\":\(jsonOptionalString(room.name)),"
                + "\"points\":[\(ptsJSON)]"
                + "}"
        }.joined(separator: ",")

        let furnitureJSON = snap.pieces.map { piece -> String in
            "{"
                + "\"name\":\(jsonOptionalString(piece.name)),"
                + "\"x\":\(jsonNumber(piece.x)),"
                + "\"y\":\(jsonNumber(piece.y)),"
                + "\"elevation\":\(jsonNumber(piece.elevation)),"
                + "\"width\":\(jsonNumber(piece.width)),"
                + "\"depth\":\(jsonNumber(piece.depth)),"
                + "\"height\":\(jsonNumber(piece.height)),"
                + "\"angle\":\(jsonNumber(piece.angle)),"
                + "\"doorOrWindow\":\(piece.kind == .doorOrWindow ? "true" : "false")"
                + "}"
        }.joined(separator: ",")

        return "{"
            + "\"ok\":true,"
            + "\"damaged\":false,"
            + "\"name\":\(jsonOptionalString(snap.name)),"
            + "\"version\":\(snap.version.map { String($0) } ?? "null"),"
            + "\"levels\":\(snap.levels.count),"
            + "\"walls\":\(snap.walls.count),"
            + "\"rooms\":\(snap.rooms.count),"
            + "\"furniture\":\(snap.pieces.count),"
            + "\"doorsOrWindows\":\(doorOrWindowCount),"
            + "\"labels\":\(snap.labels.count),"
            + "\"dimensionLines\":\(snap.dimensionLines.count),"
            + "\"polylines\":\(snap.polylineCount),"
            + "\"wallsDetail\":[\(wallsJSON)],"
            + "\"roomsDetail\":[\(roomsJSON)],"
            + "\"furnitureDetail\":[\(furnitureJSON)]"
            + "}"
    }

    private static func jsonNumber(_ v: Double) -> String {
        v.isFinite ? String(v) : "null"
    }

    private static func jsonOptionalString(_ s: String?) -> String {
        s.map(jsonString) ?? "null"
    }

    private static func jsonString(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x00..<0x20:
                let hex = String(scalar.value, radix: 16, uppercase: false)
                out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }
}
