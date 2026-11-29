import Foundation
import RoomcraftCore

enum SceneCommands {
    static func run(_ command: String, _ args: [String]) {
        guard command == "export-obj", args.count == 2 else {
            fail("usage: roomcraft export-obj <in.sh3d> <out.obj>")
        }

        let inURL = URL(fileURLWithPath: args[0])
        let outURL = URL(fileURLWithPath: args[1])
        let mtlURL = outURL.deletingPathExtension().appendingPathExtension("mtl")
        let mtlFileName = mtlURL.lastPathComponent

        do {
            let doc = try Sh3dDocument.open(url: inURL)
            let parts = try SceneBuilder.build(doc)
            let exported = SceneExport.obj(parts, mtlFileName: mtlFileName)
            try Data(exported.obj.utf8).write(to: outURL, options: .atomic)
            try Data(exported.mtl.utf8).write(to: mtlURL, options: .atomic)
        } catch {
            fail("export-obj failed: \(error)")
        }
    }
}
