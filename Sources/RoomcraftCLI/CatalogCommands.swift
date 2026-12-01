import Foundation
import RoomcraftCore

enum CatalogCommands {
    static func run(_ command: String, _ args: [String]) {
        switch command {
        case "catalog-search":
            runSearch(args)
        case "catalog-place":
            runPlace(args)
        default:
            fail("Unknown catalog command: \(command)")
        }
    }

    private static func loadIndex(_ path: String) -> CatalogIndex {
        do {
            return try CatalogIndex.decode(Data(contentsOf: URL(fileURLWithPath: path)))
        } catch {
            fail("index: \(error)")
        }
    }

    /// roomcraft catalog-search <index.json> <query...>
    private static func runSearch(_ args: [String]) {
        guard args.count >= 2 else { fail("usage: roomcraft catalog-search <index.json> <query...>") }
        let index = loadIndex(args[0])
        let found = CatalogSearch.search(index.pieces, query: args.dropFirst().joined(separator: " "))
        print("\(found.count) résultat(s)")
        for piece in found.prefix(20) {
            print("\(piece.name.fr) | \(piece.name.en) | \(piece.category.fr) | \(piece.library) | \(piece.id)")
        }
    }

    /// roomcraft catalog-place <index.json> <packages-dir> <in.sh3d|-> <out.sh3d> <catalogId|all:<library>>...
    /// Places the pieces in a row (x += 100 cm). Packages are read from <packages-dir>/<library>/<asset>.zip.
    private static func runPlace(_ args: [String]) {
        guard args.count >= 5 else {
            fail("usage: roomcraft catalog-place <index.json> <packages-dir> <in.sh3d|-> <out.sh3d> <catalogId|all:<library>>...")
        }
        let index = loadIndex(args[0])
        let packagesDir = URL(fileURLWithPath: args[1])
        do {
            var document: Sh3dDocument
            if args[2] == "-" {
                document = try Sh3dDocument.open(data: emptyHome())
            } else {
                document = try Sh3dDocument.open(url: URL(fileURLWithPath: args[2]))
            }
            var wanted: [CatalogPiece] = []
            for token in args.dropFirst(4) {
                if token.hasPrefix("all:") {
                    let lib = String(token.dropFirst(4))
                    wanted += index.pieces.filter { $0.library == lib }
                } else if let piece = index.pieces.first(where: { $0.id == token }) {
                    wanted.append(piece)
                } else {
                    fail("unknown catalog id: \(token)")
                }
            }
            var x = 0.0
            var placed: [String] = []
            for piece in wanted {
                let url = packagesDir.appendingPathComponent(piece.library)
                    .appendingPathComponent("\(piece.asset).zip")
                let package = try CatalogPackage.read(Data(contentsOf: url))
                placed.append(try document.placeCatalogPiece(piece, package: package, x: x, y: 0, level: nil))
                x += 100
            }
            try document.save(to: URL(fileURLWithPath: args[3]))
            print("{\"ok\":true,\"placed\":\(placed.count)}")
        } catch {
            fail("catalog-place: \(error)")
        }
    }

    /// Minimal empty home, same shape as a new Sweet Home 3D home.
    static func emptyHome() throws -> Data {
        let xml = "<?xml version='1.0'?>\n<home version='7400' wallHeight='250.0'>\n</home>\n"
        let archive = Sh3dArchive(entries: [ArchiveEntry(path: "Home.xml", data: Data(xml.utf8))])
        return try archive.data()
    }
}

/// roomcraft set-background <in.sh3d|-> <out.sh3d> <image> <scaleCm> <x1> <y1> <x2> <y2> [xOrigin yOrigin [levelId]]
enum BackgroundCommands {
    static func run(_ args: [String]) {
        guard args.count >= 8, let scale = Double(args[3]), let x1 = Double(args[4]), let y1 = Double(args[5]),
              let x2 = Double(args[6]), let y2 = Double(args[7]) else {
            fail("usage: roomcraft set-background <in.sh3d|-> <out.sh3d> <image> <scaleCm> <x1> <y1> <x2> <y2> [xOrigin yOrigin [levelId]]")
        }
        do {
            var doc = args[0] == "-"
                ? try Sh3dDocument.open(data: CatalogCommands.emptyHome())
                : try Sh3dDocument.open(url: URL(fileURLWithPath: args[0]))
            let image = URL(fileURLWithPath: args[2])
            let spec = PlanBackgroundImage(
                image: "", scaleDistance: scale, start: PlanPoint(x: x1, y: y1), end: PlanPoint(x: x2, y: y2),
                xOrigin: args.count > 8 ? Double(args[8]) ?? 0 : 0, yOrigin: args.count > 9 ? Double(args[9]) ?? 0 : 0)
            try doc.setBackgroundImage(Data(contentsOf: image), fileName: image.lastPathComponent, spec,
                                       level: args.count > 10 ? args[10] : nil)
            try doc.save(to: URL(fileURLWithPath: args[1]))
            print("{\"ok\":true}")
        } catch {
            fail("set-background: \(error)")
        }
    }
}
