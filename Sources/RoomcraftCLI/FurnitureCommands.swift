import Foundation
import RoomcraftCore

enum FurnitureCommands {
    static func run(_ command: String, _ args: [String]) {
        switch command {
        case "template":
            runTemplate(args)
        case "place-furniture":
            runPlaceFurniture(args)
        default:
            fail("Unknown furniture command: \(command)")
        }
    }

    private static func runTemplate(_ args: [String]) {
        guard args.count == 4,
              let width = Double(args[1]),
              let height = Double(args[2]),
              let depth = Double(args[3]) else {
            fail("usage: roomcraft template <cabinet|table> <width> <height> <depth>")
        }

        let kind = args[0]
        let recipe: FurnitureRecipe
        do {
            switch kind {
            case "cabinet":
                recipe = try FurnitureTemplates.cabinet(
                    name: "Cabinet",
                    width: width,
                    height: height,
                    depth: depth,
                    body: PartMaterial(color: "#C8A27A"),
                    facade: PartMaterial(color: "#F2F0EB"),
                    handle: PartMaterial(color: "#3A3A3A")
                )
            case "table":
                recipe = try FurnitureTemplates.table(
                    name: "Table",
                    width: width,
                    height: height,
                    depth: depth,
                    top: PartMaterial(color: "#B5835A"),
                    legs: PartMaterial(color: "#2E2E2E")
                )
            default:
                fail("Unknown template '\(kind)' (expected cabinet or table)")
            }

            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(recipe)
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } catch {
            fail("template failed: \(error)")
        }
    }

    private static func runPlaceFurniture(_ args: [String]) {
        guard args.count == 5 || args.count == 6,
              let x = Double(args[3]),
              let y = Double(args[4]) else {
            fail("usage: roomcraft place-furniture <in.sh3d> <out.sh3d> <recipe.json> <x> <y> [angleDeg]")
        }
        let angleDeg: Double
        if args.count == 6 {
            guard let parsed = Double(args[5]) else {
                fail("Invalid angleDeg: \(args[5])")
            }
            angleDeg = parsed
        } else {
            angleDeg = 0
        }

        do {
            let inURL = URL(fileURLWithPath: args[0])
            let outURL = URL(fileURLWithPath: args[1])
            let recipeURL = URL(fileURLWithPath: args[2])

            let recipeData = try Data(contentsOf: recipeURL)
            let recipe = try JSONDecoder().decode(FurnitureRecipe.self, from: recipeData)

            var doc = try Sh3dDocument.open(url: inURL)
            let id = try FurnitureBaking.place(recipe, in: &doc, x: x, y: y, angleDegrees: angleDeg)
            try doc.save(to: outURL)
            print(id)
        } catch {
            fail("place-furniture failed: \(error)")
        }
    }
}
