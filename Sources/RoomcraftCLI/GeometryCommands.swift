import Foundation
import RoomcraftCore

enum GeometryCommands {
    static func run(_ command: String, _ args: [String]) {
        guard command == "wall-outlines", args.count == 1 else {
            fail("usage: roomcraft wall-outlines <file.sh3d>")
        }
        let path = args[0]
        do {
            let archive = try Sh3dArchive.read(from: URL(fileURLWithPath: path))
            guard let xmlData = archive["Home.xml"] else {
                fail("No Home.xml in archive: \(path)")
            }
            let doc = try XMLCodec.parse(xmlData)
            var wallInputs: [WallGeometryInput] = []
            for el in doc.root.elements(named: "wall") {
                guard let id = el.attribute("id"),
                      let xStart = sh3dParseNumber(el.attribute("xStart")),
                      let yStart = sh3dParseNumber(el.attribute("yStart")),
                      let xEnd = sh3dParseNumber(el.attribute("xEnd")),
                      let yEnd = sh3dParseNumber(el.attribute("yEnd")),
                      let thickness = sh3dParseNumber(el.attribute("thickness")) else {
                    fail("Invalid <wall> element in \(path)")
                }
                let arcExtent = sh3dParseNumber(el.attribute("arcExtent"))
                let wallAtStart = el.attribute("wallAtStart")
                let wallAtEnd = el.attribute("wallAtEnd")
                wallInputs.append(WallGeometryInput(
                    id: id,
                    start: PlanPoint(xStart, yStart),
                    end: PlanPoint(xEnd, yEnd),
                    thickness: thickness,
                    arcExtent: arcExtent,
                    wallAtStart: wallAtStart,
                    wallAtEnd: wallAtEnd
                ))
            }

            let outlines = WallGeometry.outlines(wallInputs)
            var jsonPayload: [String: [[Double]]] = [:]
            jsonPayload.reserveCapacity(outlines.count)
            for (id, pts) in outlines {
                jsonPayload[id] = pts.map { [$0.x, $0.y] }
            }
            let data = try JSONEncoder().encode(jsonPayload)
            guard let line = String(data: data, encoding: .utf8) else {
                fail("Failed to encode JSON")
            }
            print(line)
        } catch {
            fail("Error: \(error)")
        }
    }
}
