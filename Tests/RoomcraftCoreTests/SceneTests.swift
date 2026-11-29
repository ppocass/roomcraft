import XCTest
@testable import RoomcraftCore

final class SceneTests: XCTestCase {
    private func openFixture(_ name: String) throws -> Sh3dDocument {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d")
        )
        return try Sh3dDocument.open(url: url)
    }

    private func makeInMemoryDocument(xml: String, entries: [String: Data] = [:]) throws -> Sh3dDocument {
        var archiveEntries = [ArchiveEntry(path: "Home.xml", data: Data(xml.utf8))]
        for (path, data) in entries.sorted(by: { $0.key < $1.key }) {
            archiveEntries.append(ArchiveEntry(path: path, data: data))
        }
        let zipData = try Sh3dArchive(entries: archiveEntries).data()
        return try Sh3dDocument.open(data: zipData)
    }

    private func countByKind(_ parts: [ScenePart]) -> [ScenePartKind: Int] {
        var counts: [ScenePartKind: Int] = [:]
        for p in parts {
            counts[p.kind, default: 0] += 1
        }
        return counts
    }

    private func boundingBox(of mesh: TriMesh) -> (min: Vec3, max: Vec3)? {
        guard let first = mesh.positions.first else { return nil }
        var mn = first
        var mx = first
        for p in mesh.positions.dropFirst() {
            mn.x = min(mn.x, p.x); mn.y = min(mn.y, p.y); mn.z = min(mn.z, p.z)
            mx.x = max(mx.x, p.x); mx.y = max(mx.y, p.y); mx.z = max(mx.z, p.z)
        }
        return (mn, mx)
    }

    func testF1WallsPartCounts() throws {
        let doc = try openFixture("f1-walls")
        let parts = try SceneBuilder.build(doc)
        let counts = countByKind(parts)
        XCTAssertEqual(counts[.wallLeft], 4)
        XCTAssertEqual(counts[.wallRight], 4)
        XCTAssertEqual(counts[.wallTop], 4)
        XCTAssertEqual(counts[.wallEnds], 4)
        XCTAssertEqual(counts[.floor], 1)
        XCTAssertEqual(counts[.ceiling], 1)
        XCTAssertNil(counts[.baseboard])
        XCTAssertNil(counts[.furniture])
    }

    func testF2FurniturePartCountsAndColors() throws {
        let doc = try openFixture("f2-furniture")
        let parts = try SceneBuilder.build(doc)
        let counts = countByKind(parts)
        XCTAssertEqual(counts[.wallLeft], 4)
        XCTAssertEqual(counts[.wallRight], 4)
        XCTAssertEqual(counts[.wallTop], 4)
        XCTAssertEqual(counts[.wallEnds], 4)
        XCTAssertEqual(counts[.floor], 1)
        XCTAssertEqual(counts[.ceiling], 1)
        XCTAssertEqual(counts[.furniture], 3)

        let floorPart = try XCTUnwrap(parts.first { $0.kind == .floor })
        XCTAssertEqual(floorPart.material.color, 0xD0D0D0)

        let ceilingPart = try XCTUnwrap(parts.first { $0.kind == .ceiling })
        XCTAssertEqual(ceilingPart.material.color, 0xFFFFFF)

        let furnitureParts = parts.filter { $0.kind == .furniture }
        XCTAssertEqual(furnitureParts.count, 3)
        for fp in furnitureParts {
            // CubeMat Kd 0.8 0.6 0.4 -> 0xCC9966
            XCTAssertEqual(fp.material.color, 0xCC9966)
        }
    }

    func testF2DoorOpeningCutout() throws {
        let doc = try openFixture("f2-furniture")
        let parts = try SceneBuilder.build(doc)
        let wallParts = parts.filter {
            $0.kind == .wallLeft || $0.kind == .wallRight || $0.kind == .wallTop || $0.kind == .wallEnds
        }

        // Door 'Porte' at x=200, plan y=300, width=90 (x:155..245), height=210 (y:0..210)
        for wp in wallParts {
            let m = wp.mesh
            for t in stride(from: 0, to: m.indices.count, by: 3) {
                let p0 = m.positions[Int(m.indices[t])]
                let p1 = m.positions[Int(m.indices[t + 1])]
                let p2 = m.positions[Int(m.indices[t + 2])]
                let cx = (p0.x + p1.x + p2.x) / 3.0
                let cy = (p0.y + p1.y + p2.y) / 3.0
                let cz = (p0.z + p1.z + p2.z) / 3.0
                let insideDoor = (cx > 160 && cx < 240) && (cy > 5 && cy < 205) && (cz > 290 && cz < 310)
                XCTAssertFalse(insideDoor, "Wall triangle centroid inside door opening: \(wp.kind) (\(cx), \(cy), \(cz))")
            }
        }

        // Bottom wall must have lintel above door (y between 210 and 250 at x=200)
        let bottomWallLeft = try XCTUnwrap(parts.first { $0.elementId == "wall-57245d1b-f301-41a2-9241-a0cc55a8ca7e" && $0.kind == .wallLeft })
        let hasLintelTri = stride(from: 0, to: bottomWallLeft.mesh.indices.count, by: 3).contains { t in
            let p0 = bottomWallLeft.mesh.positions[Int(bottomWallLeft.mesh.indices[t])]
            let p1 = bottomWallLeft.mesh.positions[Int(bottomWallLeft.mesh.indices[t + 1])]
            let p2 = bottomWallLeft.mesh.positions[Int(bottomWallLeft.mesh.indices[t + 2])]
            let cx = (p0.x + p1.x + p2.x) / 3.0
            let cy = (p0.y + p1.y + p2.y) / 3.0
            return cx > 160 && cx < 240 && cy > 210 && cy < 250
        }
        XCTAssertTrue(hasLintelTri)
    }

    func testF3LevelsPartCountsAndFilter() throws {
        let doc = try openFixture("f3-levels")
        let allParts = try SceneBuilder.build(doc)
        let counts = countByKind(allParts)
        XCTAssertEqual(counts[.wallLeft], 8)
        XCTAssertEqual(counts[.wallRight], 8)
        XCTAssertEqual(counts[.wallTop], 8)
        XCTAssertEqual(counts[.wallEnds], 8)
        XCTAssertEqual(counts[.baseboard], 1)

        var opts = SceneBuildOptions()
        opts.levelId = "level-ce47b2a3-6407-4b29-a540-08d17af32ee2" // Etage
        let etageParts = try SceneBuilder.build(doc, options: opts)
        XCTAssertEqual(countByKind(etageParts)[.wallLeft], 4)
        XCTAssertNil(countByKind(etageParts)[.baseboard])
        for p in etageParts {
            let bb = try XCTUnwrap(boundingBox(of: p.mesh))
            XCTAssertEqual(bb.min.y, 262.0, accuracy: 1e-6)
            XCTAssertEqual(bb.max.y, 512.0, accuracy: 1e-6)
        }
    }

    func testCeilingHeightOnF3EtageLevel() throws {
        var doc = try openFixture("f3-levels")
        var room = XElement(name: "room")
        room.setAttribute("id", "room-etage")
        room.setAttribute("level", "level-ce47b2a3-6407-4b29-a540-08d17af32ee2")
        for (x, y) in [(0.0, 0.0), (400.0, 0.0), (400.0, 300.0), (0.0, 300.0)] {
            var pt = XElement(name: "point")
            pt.setAttribute("x", "\(x)")
            pt.setAttribute("y", "\(y)")
            room.children.append(.element(pt))
        }
        doc.home.root.children.append(.element(room))

        var opts = SceneBuildOptions()
        opts.levelId = "level-ce47b2a3-6407-4b29-a540-08d17af32ee2"
        let parts = try SceneBuilder.build(doc, options: opts)

        let floorPart = try XCTUnwrap(parts.first { $0.kind == .floor && $0.elementId == "room-etage" })
        let floorBB = try XCTUnwrap(boundingBox(of: floorPart.mesh))
        XCTAssertEqual(floorBB.min.y, 262.0, accuracy: 1e-6)
        XCTAssertEqual(floorBB.max.y, 262.0, accuracy: 1e-6)
        XCTAssertEqual(floorPart.mesh.normals.first?.y ?? 0, 1.0, accuracy: 1e-6)

        let ceilingPart = try XCTUnwrap(parts.first { $0.kind == .ceiling && $0.elementId == "room-etage" })
        let ceilBB = try XCTUnwrap(boundingBox(of: ceilingPart.mesh))
        XCTAssertEqual(ceilBB.min.y, 512.0, accuracy: 1e-6)
        XCTAssertEqual(ceilBB.max.y, 512.0, accuracy: 1e-6)
        XCTAssertEqual(ceilingPart.mesh.normals.first?.y ?? 0, -1.0, accuracy: 1e-6)
    }

    func testF3BaseboardPresentAndInterruptedByDoorOnly() throws {
        // Original f3: mitered outer left side spans x=-5..405, y=0..8 (single prism = 12 triangles)
        let doc = try openFixture("f3-levels")
        let parts = try SceneBuilder.build(doc)
        let bb = try XCTUnwrap(parts.first { $0.kind == .baseboard })
        let bbBox = try XCTUnwrap(boundingBox(of: bb.mesh))
        XCTAssertEqual(bbBox.min.y, 0.0, accuracy: 1e-6)
        XCTAssertEqual(bbBox.max.y, 8.0, accuracy: 1e-6)
        XCTAssertEqual(bbBox.min.x, -5.0, accuracy: 1e-6)
        XCTAssertEqual(bbBox.max.x, 405.0, accuracy: 1e-6)
        XCTAssertEqual(bb.mesh.triangleCount, 12)

        // Add a window at elevation=90 (above baseboard height=8): baseboard must stay uninterrupted
        var docWithWindow = doc
        var win = XElement(name: "doorOrWindow")
        win.setAttribute("id", "win-1")
        win.setAttribute("level", "level-05897a13-b52c-4d52-b8b3-70c91b614fca")
        win.setAttribute("x", "200.0")
        win.setAttribute("y", "0.0")
        win.setAttribute("elevation", "90.0")
        win.setAttribute("width", "100.0")
        win.setAttribute("depth", "10.0")
        win.setAttribute("height", "100.0")
        docWithWindow.home.root.children.append(.element(win))
        let partsWin = try SceneBuilder.build(docWithWindow)
        let bbWin = try XCTUnwrap(partsWin.first { $0.kind == .baseboard })
        XCTAssertEqual(bbWin.mesh.triangleCount, 12)
        let spansCenter = stride(from: 0, to: bbWin.mesh.indices.count, by: 3).contains { t in
            let xs = (0..<3).map { bbWin.mesh.positions[Int(bbWin.mesh.indices[t + $0])].x }
            return (xs.min() ?? 0) < 160 && (xs.max() ?? 0) > 240
        }
        XCTAssertTrue(spansCenter)

        // Add a door at elevation=0 (< baseboard height=8): baseboard must be interrupted into 2 prisms
        var docWithDoor = doc
        var door = XElement(name: "doorOrWindow")
        door.setAttribute("id", "door-1")
        door.setAttribute("level", "level-05897a13-b52c-4d52-b8b3-70c91b614fca")
        door.setAttribute("x", "200.0")
        door.setAttribute("y", "0.0")
        door.setAttribute("elevation", "0.0")
        door.setAttribute("width", "90.0")
        door.setAttribute("depth", "10.0")
        door.setAttribute("height", "210.0")
        docWithDoor.home.root.children.append(.element(door))
        let partsDoor = try SceneBuilder.build(docWithDoor)
        let bbDoor = try XCTUnwrap(partsDoor.first { $0.kind == .baseboard })
        XCTAssertEqual(bbDoor.mesh.triangleCount, 24)
        for p in bbDoor.mesh.positions {
            XCTAssertFalse(p.x > 155.01 && p.x < 244.99, "Baseboard vertex inside door gap at x=\(p.x)")
        }
        for t in stride(from: 0, to: bbDoor.mesh.indices.count, by: 3) {
            let xs = (0..<3).map { bbDoor.mesh.positions[Int(bbDoor.mesh.indices[t + $0])].x }
            XCTAssertFalse((xs.min() ?? 0) < 200 && (xs.max() ?? 0) > 200, "Baseboard triangle crosses door gap")
        }
        let bbDoorBox = try XCTUnwrap(boundingBox(of: bbDoor.mesh))
        XCTAssertEqual(bbDoorBox.min.x, -5.0, accuracy: 1e-6)
        XCTAssertEqual(bbDoorBox.max.x, 405.0, accuracy: 1e-6)
    }

    func testF4AnglesPartCounts() throws {
        let doc = try openFixture("f4-angles")
        let parts = try SceneBuilder.build(doc)
        let counts = countByKind(parts)
        XCTAssertEqual(counts[.wallLeft], 11)
        XCTAssertEqual(counts[.wallRight], 11)
        XCTAssertEqual(counts[.wallTop], 11)
        XCTAssertEqual(counts[.wallEnds], 11)
    }

    func testF2FurnitureBoundingBoxAndAngle() throws {
        let doc = try openFixture("f2-furniture")
        let parts = try SceneBuilder.build(doc)

        // Table: x=200, y=150, width=120, depth=80, height=75, angle=0
        let table = try XCTUnwrap(parts.first { $0.elementId == "pieceOfFurniture-eeecb734-f1c5-4fe1-8401-98c82be72495" })
        let tableBox = try XCTUnwrap(boundingBox(of: table.mesh))
        XCTAssertEqual(tableBox.min.x, 140.0, accuracy: 1e-4)
        XCTAssertEqual(tableBox.max.x, 260.0, accuracy: 1e-4)
        XCTAssertEqual(tableBox.min.y, 0.0, accuracy: 1e-4)
        XCTAssertEqual(tableBox.max.y, 75.0, accuracy: 1e-4)
        XCTAssertEqual(tableBox.min.z, 110.0, accuracy: 1e-4)
        XCTAssertEqual(tableBox.max.z, 190.0, accuracy: 1e-4)

        // Armoire: x=60, y=40, width=100, depth=60, height=200, angle=pi/2 -> X span=depth(60): [30, 90], Z span=width(100): [-10, 90]
        let armoire = try XCTUnwrap(parts.first { $0.elementId == "pieceOfFurniture-d4db892c-8ddd-4410-a127-d3845260e83d" })
        let armoireBox = try XCTUnwrap(boundingBox(of: armoire.mesh))
        XCTAssertEqual(armoireBox.min.x, 30.0, accuracy: 1e-4)
        XCTAssertEqual(armoireBox.max.x, 90.0, accuracy: 1e-4)
        XCTAssertEqual(armoireBox.min.y, 0.0, accuracy: 1e-4)
        XCTAssertEqual(armoireBox.max.y, 200.0, accuracy: 1e-4)
        XCTAssertEqual(armoireBox.min.z, -10.0, accuracy: 1e-4)
        XCTAssertEqual(armoireBox.max.z, 90.0, accuracy: 1e-4)
    }

    func testModelRotationMirrorColorAndVisibilityInMemory() throws {
        // Asymmetric wedge OBJ: x in [0, 2], y in [0, 1], z in [0, 4]
        // modelRotation = "0 0 -1 0 1 0 1 0 0" maps (x, y, z) -> (-z, y, x), so rotated X in [-4, 0], Y in [0, 1], Z in [0, 2].
        // Scaling to width=10, height=5, depth=20 centered at (100, 50, 200) with elevation=50 ->
        // X in [95, 105], Y in [50, 55], Z in [190, 210].
        let wedgeObj = """
        v 0 0 0
        v 2 0 0
        v 2 0 4
        v 0 0 4
        v 0 1 0
        v 2 1 0
        v 2 1 4
        v 0 1 4
        f 1 2 3 4
        f 5 8 7 6
        f 1 5 6 2
        f 2 6 7 3
        f 3 7 8 4
        f 4 8 5 1
        """
        let xml = """
        <?xml version='1.0'?>
        <home version='7400' wallHeight='250.0'>
          <pieceOfFurniture id='p1' model='m/wedge.obj' x='100.0' y='200.0' elevation='50.0' width='10.0' depth='20.0' height='5.0' color='FFFF2200' modelRotation='0 0 -1 0 1 0 1 0 0'/>
          <pieceOfFurniture id='p2' model='m/wedge.obj' x='0.0' y='0.0' width='10.0' depth='20.0' height='5.0' visible='false' modelMirrored='true'/>
        </home>
        """
        let doc = try makeInMemoryDocument(xml: xml, entries: ["m/wedge.obj": Data(wedgeObj.utf8)])

        let visibleOnly = try SceneBuilder.build(doc)
        XCTAssertEqual(visibleOnly.count, 1)
        let p1 = try XCTUnwrap(visibleOnly.first)
        XCTAssertEqual(p1.elementId, "p1")
        XCTAssertEqual(p1.material.color, 0xFF2200)
        let box = try XCTUnwrap(boundingBox(of: p1.mesh))
        XCTAssertEqual(box.min.x, 95.0, accuracy: 1e-6)
        XCTAssertEqual(box.max.x, 105.0, accuracy: 1e-6)
        XCTAssertEqual(box.min.y, 50.0, accuracy: 1e-6)
        XCTAssertEqual(box.max.y, 55.0, accuracy: 1e-6)
        XCTAssertEqual(box.min.z, 190.0, accuracy: 1e-6)
        XCTAssertEqual(box.max.z, 210.0, accuracy: 1e-6)

        var opts = SceneBuildOptions()
        opts.includeInvisible = true
        let allParts = try SceneBuilder.build(doc, options: opts)
        XCTAssertEqual(allParts.count, 2)
        // Verify mirrored piece has outward normals (top face at y=5 has normal +Y)
        let p2 = try XCTUnwrap(allParts.first { $0.elementId == "p2" })
        XCTAssertTrue(p2.mesh.normals.contains { $0.y > 0.9 })
    }

    func testRootEntryContentDetectionAndBoxFallback() throws {
        let objText = """
        v 0 0 0
        v 1 0 0
        v 1 0 1
        v 0 0 1
        v 0 1 0
        v 1 1 0
        v 1 1 1
        v 0 1 1
        f 1 2 3 4
        f 5 8 7 6
        f 1 5 6 2
        f 2 6 7 3
        f 3 7 8 4
        f 4 8 5 1
        """
        let fakeBinary = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01])
        let xml = """
        <?xml version='1.0'?>
        <home version='7400' wallHeight='250.0'>
          <pieceOfFurniture id='bin' model='0' x='10.0' y='20.0' width='30.0' depth='40.0' height='50.0'/>
          <pieceOfFurniture id='rawObj' model='2' x='100.0' y='200.0' width='20.0' depth='10.0' height='15.0'/>
        </home>
        """
        let doc = try makeInMemoryDocument(xml: xml, entries: [
            "0": fakeBinary,
            "2": Data(objText.utf8),
        ])
        let parts = try SceneBuilder.build(doc)
        XCTAssertEqual(parts.count, 2)

        let binPart = try XCTUnwrap(parts.first { $0.elementId == "bin" })
        let binBox = try XCTUnwrap(boundingBox(of: binPart.mesh))
        XCTAssertEqual(binBox.min.x, -5.0, accuracy: 1e-6)
        XCTAssertEqual(binBox.max.x, 25.0, accuracy: 1e-6)
        XCTAssertEqual(binBox.min.y, 0.0, accuracy: 1e-6)
        XCTAssertEqual(binBox.max.y, 50.0, accuracy: 1e-6)
        XCTAssertEqual(binBox.min.z, 0.0, accuracy: 1e-6)
        XCTAssertEqual(binBox.max.z, 40.0, accuracy: 1e-6)

        let rawPart = try XCTUnwrap(parts.first { $0.elementId == "rawObj" })
        let rawBox = try XCTUnwrap(boundingBox(of: rawPart.mesh))
        XCTAssertEqual(rawBox.max.x - rawBox.min.x, 20.0, accuracy: 1e-6)
        XCTAssertEqual(rawBox.max.y - rawBox.min.y, 15.0, accuracy: 1e-6)
        XCTAssertEqual(rawBox.max.z - rawBox.min.z, 10.0, accuracy: 1e-6)
    }

    func testSlopedWallHeightAtEnd() throws {
        let xml = """
        <?xml version='1.0'?>
        <home version='7400' wallHeight='250.0'>
          <wall id='w-sloped' xStart='0.0' yStart='0.0' xEnd='400.0' yEnd='0.0' height='180.0' heightAtEnd='280.0' thickness='10.0'/>
        </home>
        """
        let doc = try makeInMemoryDocument(xml: xml)
        let parts = try SceneBuilder.build(doc)
        let wallLeft = try XCTUnwrap(parts.first { $0.elementId == "w-sloped" && $0.kind == .wallLeft })
        let startTop = wallLeft.mesh.positions.filter { abs($0.x) < 1e-6 }.map(\.y).max()
        let endTop = wallLeft.mesh.positions.filter { abs($0.x - 400.0) < 1e-6 }.map(\.y).max()
        XCTAssertEqual(startTop ?? 0, 180.0, accuracy: 1e-6)
        XCTAssertEqual(endTop ?? 0, 280.0, accuracy: 1e-6)
    }

    func testSceneExportObjParsedByObjMeshAndMtlLibrary() throws {
        let doc = try openFixture("f2-furniture")
        let parts = try SceneBuilder.build(doc)
        let exported = SceneExport.obj(parts, mtlFileName: "scene.mtl")

        let parsedObj = try ObjMesh.parse(exported.obj)
        let parsedMtl = try MtlLibrary.parse(exported.mtl)

        XCTAssertEqual(parsedObj.materialLibraries, ["scene.mtl"])
        let mtlNames = Set(parsedMtl.map(\.name))
        XCTAssertFalse(mtlNames.isEmpty)

        let nonEmptyParts = parts.filter { $0.mesh.triangleCount > 0 }
        XCTAssertEqual(parsedObj.groups.count, nonEmptyParts.count)
        for group in parsedObj.groups {
            let comps = group.name.split(separator: "_")
            XCTAssertEqual(comps.count, 3)
            XCTAssertNotNil(ScenePartKind(rawValue: String(comps[0])))
            XCTAssertNotNil(Int(comps[2]))
            let mat = try XCTUnwrap(group.material)
            XCTAssertTrue(mtlNames.contains(mat))
        }

        let expectedTris = nonEmptyParts.reduce(0) { $0 + $1.mesh.triangleCount }
        let actualTris = parsedObj.groups.reduce(0) { $0 + $1.faces.count }
        XCTAssertEqual(actualTris, expectedTris)
    }
}
