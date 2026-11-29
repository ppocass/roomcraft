import XCTest
@testable import RoomcraftCore

final class HomeGroupTests: XCTestCase {
    private func openFixture(_ name: String) throws -> Sh3dDocument {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d")
        )
        return try Sh3dDocument.open(url: url)
    }

    private func emptyHomeDoc() throws -> XDocument {
        let xml = "<?xml version='1.0'?><home version='7400' name='Test' wallHeight='250.0'/>"
        return try XMLCodec.parse(Data(xml.utf8))
    }

    private func addPiece(
        to doc: inout XDocument,
        id: String,
        name: String,
        x: Double,
        y: Double,
        width: Double,
        depth: Double,
        height: Double,
        elevation: Double = 0,
        angle: Double = 0,
        level: String? = nil
    ) {
        var el = XElement(name: "pieceOfFurniture")
        el.setAttribute("id", id)
        el.setAttribute("name", name)
        if let level { el.setAttribute("level", level) }
        el.setAttribute("x", sh3dNumber(x))
        el.setAttribute("y", sh3dNumber(y))
        el.setAttribute("elevation", sh3dNumber(elevation))
        el.setAttribute("angle", sh3dNumber(angle))
        el.setAttribute("width", sh3dNumber(width))
        el.setAttribute("depth", sh3dNumber(depth))
        el.setAttribute("height", sh3dNumber(height))
        doc.insertInSH3DOrder(el)
    }

    func testGroupTwoPiecesFromF2BoundingBoxAndUnchangedChildren() throws {
        var sh3d = try openFixture("f2-furniture")
        let snapBefore = try sh3d.snapshot
        let tableBefore = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Table" })
        let armoireBefore = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Armoire" })

        let groupId = try sh3d.home.groupPieces([tableBefore.id, armoireBefore.id], name: "Ensemble")
        XCTAssertTrue(groupId.hasPrefix("furnitureGroup-"))

        let groupEl = try XCTUnwrap(sh3d.home.element(id: groupId))
        XCTAssertEqual(groupEl.name, "furnitureGroup")
        XCTAssertEqual(groupEl.attribute("name"), "Ensemble")
        XCTAssertNil(groupEl.attribute("level"))
        // Table: x=[140,260], y=[110,190], h=[0,75]
        // Armoire (90 deg): x=[30,90], y=[-10,90], h=[0,200]
        // Combined: x=[30,260] -> cx=145, w=230; y=[-10,190] -> cy=90, d=200; h=200, elev=0
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("x")) ?? .nan, 145.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("y")) ?? .nan, 90.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("width")) ?? .nan, 230.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("depth")) ?? .nan, 200.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("height")) ?? .nan, 200.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("elevation")) ?? .nan, 0.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("angle")) ?? .nan, 0.0, accuracy: 1e-4)

        let snapAfter = try sh3d.snapshot
        let tableAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == tableBefore.id })
        let armoireAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == armoireBefore.id })
        let porteAfter = try XCTUnwrap(snapAfter.pieces.first { $0.name == "Porte" })

        XCTAssertEqual(tableAfter.x, tableBefore.x, accuracy: 1e-6)
        XCTAssertEqual(tableAfter.y, tableBefore.y, accuracy: 1e-6)
        XCTAssertEqual(tableAfter.angle, tableBefore.angle, accuracy: 1e-6)
        XCTAssertEqual(tableAfter.groupPath, [groupId])

        XCTAssertEqual(armoireAfter.x, armoireBefore.x, accuracy: 1e-6)
        XCTAssertEqual(armoireAfter.y, armoireBefore.y, accuracy: 1e-6)
        XCTAssertEqual(armoireAfter.angle, armoireBefore.angle, accuracy: 1e-6)
        XCTAssertEqual(armoireAfter.groupPath, [groupId])

        XCTAssertEqual(porteAfter.groupPath, [])
    }

    func testUngroupRestoresOriginalPiecesList() throws {
        var sh3d = try openFixture("f2-furniture")
        let snapBefore = try sh3d.snapshot
        let tableId = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Table" }?.id)
        let armoireId = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Armoire" }?.id)

        let groupId = try sh3d.home.groupPieces([tableId, armoireId], name: "Ensemble")
        let ungroupedIds = try sh3d.home.ungroupPieces(groupId)
        XCTAssertEqual(ungroupedIds, [tableId, armoireId])
        XCTAssertNil(sh3d.home.element(id: groupId))

        let snapAfter = try sh3d.snapshot
        XCTAssertEqual(snapAfter.pieces, snapBefore.pieces)
    }

    func testMoveGroupTranslatesChildrenAndLeavesOthersUnchanged() throws {
        var sh3d = try openFixture("f2-furniture")
        let snapBefore = try sh3d.snapshot
        let table = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Table" })
        let armoire = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Armoire" })
        let porte = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Porte" })

        let groupId = try sh3d.home.groupPieces([table.id, armoire.id], name: "Ensemble")
        try sh3d.home.movePiece(id: groupId, x: 400, y: 400)

        let dx = 400.0 - 145.0
        let dy = 400.0 - 90.0
        let snapAfter = try sh3d.snapshot
        let tableAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == table.id })
        let armoireAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == armoire.id })
        let porteAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == porte.id })

        XCTAssertEqual(tableAfter.x, table.x + dx, accuracy: 1e-4)
        XCTAssertEqual(tableAfter.y, table.y + dy, accuracy: 1e-4)
        XCTAssertEqual(tableAfter.angle, table.angle, accuracy: 1e-6)

        XCTAssertEqual(armoireAfter.x, armoire.x + dx, accuracy: 1e-4)
        XCTAssertEqual(armoireAfter.y, armoire.y + dy, accuracy: 1e-4)
        XCTAssertEqual(armoireAfter.angle, armoire.angle, accuracy: 1e-6)

        XCTAssertEqual(porteAfter.x, porte.x, accuracy: 1e-6)
        XCTAssertEqual(porteAfter.y, porte.y, accuracy: 1e-6)
    }

    func testRotateGroup90DegreesUpdatesChildPositionsAndAngles() throws {
        var sh3d = try openFixture("f2-furniture")
        let snapBefore = try sh3d.snapshot
        let table = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Table" })
        let armoire = try XCTUnwrap(snapBefore.pieces.first { $0.name == "Armoire" })

        let groupId = try sh3d.home.groupPieces([table.id, armoire.id], name: "Ensemble")
        // Center is (145, 90); rotate +90 deg (pi/2) around center
        try sh3d.home.movePiece(id: groupId, x: 145, y: 90, angle: .pi / 2)

        let snapAfter = try sh3d.snapshot
        let tableAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == table.id })
        let armoireAfter = try XCTUnwrap(snapAfter.pieces.first { $0.id == armoire.id })

        // Table rel (200-145, 150-90) = (55, 60) -> rotated +90 deg: (-60, 55) -> (85, 145)
        XCTAssertEqual(tableAfter.x, 85.0, accuracy: 1e-4)
        XCTAssertEqual(tableAfter.y, 145.0, accuracy: 1e-4)
        XCTAssertEqual(tableAfter.angle, .pi / 2, accuracy: 1e-4)

        // Armoire rel (60-145, 40-90) = (-85, -50) -> rotated +90 deg: (50, -85) -> (195, 5)
        XCTAssertEqual(armoireAfter.x, 195.0, accuracy: 1e-4)
        XCTAssertEqual(armoireAfter.y, 5.0, accuracy: 1e-4)
        XCTAssertEqual(armoireAfter.angle, .pi, accuracy: 1e-4)
    }

    func testMoveAndRotateGroupTogether() throws {
        var doc = try emptyHomeDoc()
        addPiece(to: &doc, id: "p1", name: "P1", x: 100, y: 100, width: 40, depth: 40, height: 50)
        addPiece(to: &doc, id: "p2", name: "P2", x: 200, y: 100, width: 40, depth: 40, height: 50)

        let groupId = try doc.groupPieces(["p1", "p2"], name: "Pair")
        // Old center (150, 100). Move to (300, 300) and rotate +90 deg
        try doc.movePiece(id: groupId, x: 300, y: 300, angle: .pi / 2)

        let snap = try HomeSnapshot(xml: doc)
        let p1 = try XCTUnwrap(snap.pieces.first { $0.id == "p1" })
        let p2 = try XCTUnwrap(snap.pieces.first { $0.id == "p2" })

        // p1 rel (-50, 0) -> rotated (0, -50) + (300, 300) = (300, 250)
        XCTAssertEqual(p1.x, 300.0, accuracy: 1e-4)
        XCTAssertEqual(p1.y, 250.0, accuracy: 1e-4)
        XCTAssertEqual(p1.angle, .pi / 2, accuracy: 1e-4)

        // p2 rel (+50, 0) -> rotated (0, +50) + (300, 300) = (300, 350)
        XCTAssertEqual(p2.x, 300.0, accuracy: 1e-4)
        XCTAssertEqual(p2.y, 350.0, accuracy: 1e-4)
        XCTAssertEqual(p2.angle, .pi / 2, accuracy: 1e-4)
    }

    func testResizeGroupUniformX2ScalesChildrenSizesPositionsAndElevations() throws {
        var doc = try emptyHomeDoc()
        addPiece(to: &doc, id: "p1", name: "Low", x: 100, y: 100, width: 40, depth: 20, height: 50, elevation: 10)
        addPiece(to: &doc, id: "p2", name: "High", x: 200, y: 100, width: 40, depth: 20, height: 50, elevation: 30)

        let groupId = try doc.groupPieces(["p1", "p2"], name: "Pair")
        // Group bounds: x=150, y=100, width=140, depth=20, height=70, elevation=10
        try doc.resizePiece(id: groupId, width: 280, depth: 40, height: 140)

        let snap = try HomeSnapshot(xml: doc)
        let p1 = try XCTUnwrap(snap.pieces.first { $0.id == "p1" })
        let p2 = try XCTUnwrap(snap.pieces.first { $0.id == "p2" })

        XCTAssertEqual(p1.x, 50.0, accuracy: 1e-4)
        XCTAssertEqual(p1.y, 100.0, accuracy: 1e-4)
        XCTAssertEqual(p1.width, 80.0, accuracy: 1e-4)
        XCTAssertEqual(p1.depth, 40.0, accuracy: 1e-4)
        XCTAssertEqual(p1.height, 100.0, accuracy: 1e-4)
        XCTAssertEqual(p1.elevation, 10.0, accuracy: 1e-4)

        XCTAssertEqual(p2.x, 250.0, accuracy: 1e-4)
        XCTAssertEqual(p2.y, 100.0, accuracy: 1e-4)
        XCTAssertEqual(p2.width, 80.0, accuracy: 1e-4)
        XCTAssertEqual(p2.depth, 40.0, accuracy: 1e-4)
        XCTAssertEqual(p2.height, 100.0, accuracy: 1e-4)
        XCTAssertEqual(p2.elevation, 50.0, accuracy: 1e-4)
    }

    func testResizeGroupNonUniformWithRotatedChildMatchesSH3D() throws {
        var doc = try emptyHomeDoc()
        addPiece(to: &doc, id: "p1", name: "Aligned", x: 100, y: 100, width: 40, depth: 20, height: 50, angle: 0)
        addPiece(to: &doc, id: "p2", name: "Turned", x: 200, y: 100, width: 60, depth: 30, height: 50, angle: .pi / 2)

        let groupId = try doc.groupPieces(["p1", "p2"], name: "Mixed")
        // p1 x:[80,120], y:[90,110]; p2 (turned 90) x:[185,215], y:[70,130]
        // Group bounds: x=[80,215] -> cx=147.5, w=135; y=[70,130] -> cy=100, d=60; h=50
        try doc.resizePiece(id: groupId, width: 270, depth: 60, height: 50)

        let snap = try HomeSnapshot(xml: doc)
        let p1 = try XCTUnwrap(snap.pieces.first { $0.id == "p1" })
        let p2 = try XCTUnwrap(snap.pieces.first { $0.id == "p2" })

        XCTAssertEqual(p1.width, 80.0, accuracy: 1e-4)
        XCTAssertEqual(p1.depth, 20.0, accuracy: 1e-4)
        // p2 is rotated 90 deg: scaling group width x2 doubles p2's depth (along world X), keeps p2's width unchanged
        XCTAssertEqual(p2.width, 60.0, accuracy: 1e-4)
        XCTAssertEqual(p2.depth, 60.0, accuracy: 1e-4)
    }

    func testSetGroupElevationShiftsChildrenByDelta() throws {
        var doc = try emptyHomeDoc()
        addPiece(to: &doc, id: "p1", name: "P1", x: 100, y: 100, width: 40, depth: 40, height: 50, elevation: 15)
        addPiece(to: &doc, id: "p2", name: "P2", x: 200, y: 100, width: 40, depth: 40, height: 50, elevation: 40)

        let groupId = try doc.groupPieces(["p1", "p2"], name: "Pair")
        try doc.setPieceElevation(id: groupId, elevation: 65)

        let groupEl = try XCTUnwrap(doc.element(id: groupId))
        XCTAssertEqual(sh3dParseNumber(groupEl.attribute("elevation")) ?? .nan, 65.0, accuracy: 1e-4)

        let snap = try HomeSnapshot(xml: doc)
        let p1 = try XCTUnwrap(snap.pieces.first { $0.id == "p1" })
        let p2 = try XCTUnwrap(snap.pieces.first { $0.id == "p2" })
        XCTAssertEqual(p1.elevation, 65.0, accuracy: 1e-4)
        XCTAssertEqual(p2.elevation, 90.0, accuracy: 1e-4)
    }

    func testGroupPiecesErrorsSingleIdWallDifferentLevelsUnknownId() throws {
        var sh3d = try openFixture("f2-furniture")
        let snap = try sh3d.snapshot
        let tableId = try XCTUnwrap(snap.pieces.first { $0.name == "Table" }?.id)
        let wallId = try XCTUnwrap(snap.walls.first?.id)
        let docBefore = sh3d.home

        // 1) Single id
        XCTAssertThrowsError(try sh3d.home.groupPieces([tableId], name: "One")) { err in
            guard case HomeError.badAttribute = err else {
                XCTFail("Expected badAttribute, got \(err)")
                return
            }
        }
        XCTAssertEqual(sh3d.home, docBefore)

        // 2) Wall id (not a piece)
        XCTAssertThrowsError(try sh3d.home.groupPieces([tableId, wallId], name: "WithWall")) { err in
            guard case HomeError.badAttribute = err else {
                XCTFail("Expected badAttribute, got \(err)")
                return
            }
        }
        XCTAssertEqual(sh3d.home, docBefore)

        // 3) Unknown id
        XCTAssertThrowsError(try sh3d.home.groupPieces([tableId, "piece-missing"], name: "Missing")) { err in
            XCTAssertEqual(err as? HomeError, .unknownId("piece-missing"))
        }
        XCTAssertEqual(sh3d.home, docBefore)

        // 4) Different levels
        var lvlDoc = try openFixture("f3-levels").home
        let rdc = try XCTUnwrap(try HomeSnapshot(xml: lvlDoc).levels.first { $0.name == "RDC" }?.id)
        let etage = try XCTUnwrap(try HomeSnapshot(xml: lvlDoc).levels.first { $0.name == "Etage" }?.id)
        addPiece(to: &lvlDoc, id: "p-rdc", name: "RDC Chair", x: 100, y: 100, width: 40, depth: 40, height: 80, level: rdc)
        addPiece(to: &lvlDoc, id: "p-etage", name: "Etage Chair", x: 150, y: 100, width: 40, depth: 40, height: 80, level: etage)
        let lvlBefore = lvlDoc

        XCTAssertThrowsError(try lvlDoc.groupPieces(["p-rdc", "p-etage"], name: "CrossLevel")) { err in
            guard case HomeError.badAttribute(_, let attr) = err, attr == "level" else {
                XCTFail("Expected badAttribute(level), got \(err)")
                return
            }
        }
        XCTAssertEqual(lvlDoc, lvlBefore)
    }

    func testGroupAndUngroupPreserveSameLevel() throws {
        var doc = try openFixture("f3-levels").home
        let rdc = try XCTUnwrap(try HomeSnapshot(xml: doc).levels.first { $0.name == "RDC" }?.id)
        addPiece(to: &doc, id: "p1", name: "A", x: 100, y: 100, width: 40, depth: 40, height: 80, level: rdc)
        addPiece(to: &doc, id: "p2", name: "B", x: 200, y: 100, width: 40, depth: 40, height: 80, level: rdc)

        let groupId = try doc.groupPieces(["p1", "p2"], name: "RdcGroup")
        let groupEl = try XCTUnwrap(doc.element(id: groupId))
        XCTAssertEqual(groupEl.attribute("level"), rdc)

        let snapGrouped = try HomeSnapshot(xml: doc)
        XCTAssertEqual(snapGrouped.pieces.first { $0.id == "p1" }?.level, rdc)
        XCTAssertEqual(snapGrouped.pieces.first { $0.id == "p2" }?.level, rdc)

        let ids = try doc.ungroupPieces(groupId)
        XCTAssertEqual(ids, ["p1", "p2"])
        XCTAssertEqual(doc.element(id: "p1")?.attribute("level"), rdc)
        XCTAssertEqual(doc.element(id: "p2")?.attribute("level"), rdc)
    }

    func testUngroupErrorsOnUnknownOrNonGroup() throws {
        var doc = try emptyHomeDoc()
        addPiece(to: &doc, id: "p1", name: "Chair", x: 50, y: 50, width: 40, depth: 40, height: 80)

        XCTAssertThrowsError(try doc.ungroupPieces("furnitureGroup-nope")) { err in
            XCTAssertEqual(err as? HomeError, .unknownId("furnitureGroup-nope"))
        }
        XCTAssertThrowsError(try doc.ungroupPieces("p1")) { err in
            guard case HomeError.badAttribute = err else {
                XCTFail("Expected badAttribute, got \(err)")
                return
            }
        }
    }

    func testNestedGroupInGroupTransformsAndUngroup() throws {
        var doc = try emptyHomeDoc()
        addPiece(to: &doc, id: "p1", name: "P1", x: 100, y: 100, width: 20, depth: 20, height: 50, elevation: 0)
        addPiece(to: &doc, id: "p2", name: "P2", x: 140, y: 100, width: 20, depth: 20, height: 50, elevation: 10)
        addPiece(to: &doc, id: "p3", name: "P3", x: 200, y: 100, width: 20, depth: 20, height: 100, elevation: 0)

        let innerId = try doc.groupPieces(["p1", "p2"], name: "Inner")
        let outerId = try doc.groupPieces([innerId, "p3"], name: "Outer")

        // Grouping a nested piece directly must fail
        XCTAssertThrowsError(try doc.groupPieces(["p1", "p3"], name: "Invalid")) { err in
            guard case HomeError.badAttribute = err else {
                XCTFail("Expected badAttribute, got \(err)")
                return
            }
        }

        // Outer bounds: x=[90,210] -> cx=150, w=120; y=[90,110] -> cy=100, d=20; h=100, elev=0
        let outerEl = try XCTUnwrap(doc.element(id: outerId))
        XCTAssertEqual(sh3dParseNumber(outerEl.attribute("x")) ?? .nan, 150.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(outerEl.attribute("y")) ?? .nan, 100.0, accuracy: 1e-4)
        XCTAssertEqual(sh3dParseNumber(outerEl.attribute("width")) ?? .nan, 120.0, accuracy: 1e-4)

        let snapInitial = try HomeSnapshot(xml: doc)
        XCTAssertEqual(snapInitial.pieces.first { $0.id == "p1" }?.groupPath, [outerId, innerId])
        XCTAssertEqual(snapInitial.pieces.first { $0.id == "p3" }?.groupPath, [outerId])

        // Move outer by (+50, +100) and rotate +90 deg
        try doc.movePiece(id: outerId, x: 200, y: 200, angle: .pi / 2)
        // Elevate outer to +25
        try doc.setPieceElevation(id: outerId, elevation: 25)
        // Resize outer x2 (w=240, d=40, h=200)
        try doc.resizePiece(id: outerId, width: 240, depth: 40, height: 200)

        let snapTransformed = try HomeSnapshot(xml: doc)
        let p1 = try XCTUnwrap(snapTransformed.pieces.first { $0.id == "p1" })
        let p2 = try XCTUnwrap(snapTransformed.pieces.first { $0.id == "p2" })
        let p3 = try XCTUnwrap(snapTransformed.pieces.first { $0.id == "p3" })

        // p1 was rel (-50, 0) -> rot90: (0, -50) -> scaled x2 along rotated group width/depth: (0, -100) + (200, 200) = (200, 100)
        XCTAssertEqual(p1.x, 200.0, accuracy: 1e-3)
        XCTAssertEqual(p1.y, 100.0, accuracy: 1e-3)
        XCTAssertEqual(p1.angle, .pi / 2, accuracy: 1e-4)
        XCTAssertEqual(p1.width, 40.0, accuracy: 1e-3)
        XCTAssertEqual(p1.depth, 40.0, accuracy: 1e-3)
        XCTAssertEqual(p1.height, 100.0, accuracy: 1e-3)
        XCTAssertEqual(p1.elevation, 25.0, accuracy: 1e-3)

        // p2 was rel (-10, 0) -> rot90: (0, -10) -> scaled x2: (0, -20) + (200, 200) = (200, 180), elev = 25 + (35-25)*2 = 45
        XCTAssertEqual(p2.x, 200.0, accuracy: 1e-3)
        XCTAssertEqual(p2.y, 180.0, accuracy: 1e-3)
        XCTAssertEqual(p2.elevation, 45.0, accuracy: 1e-3)

        // p3 was rel (+50, 0) -> rot90: (0, +50) -> scaled x2: (0, +100) + (200, 200) = (200, 300), h=200, elev=25
        XCTAssertEqual(p3.x, 200.0, accuracy: 1e-3)
        XCTAssertEqual(p3.y, 300.0, accuracy: 1e-3)
        XCTAssertEqual(p3.height, 200.0, accuracy: 1e-3)
        XCTAssertEqual(p3.elevation, 25.0, accuracy: 1e-3)

        let outerChildren = try doc.ungroupPieces(outerId)
        XCTAssertEqual(outerChildren, [innerId, "p3"])
        let innerChildren = try doc.ungroupPieces(innerId)
        XCTAssertEqual(innerChildren, ["p1", "p2"])
    }

    func testNonGroupPieceOperationsUnchanged() throws {
        var sh3d = try openFixture("f2-furniture")
        let porte = try XCTUnwrap(try sh3d.snapshot.pieces.first { $0.name == "Porte" })

        try sh3d.home.movePiece(id: porte.id, x: 250, y: 310, angle: 0.5)
        try sh3d.home.resizePiece(id: porte.id, width: 100, depth: 12, height: 220)
        try sh3d.home.setPieceElevation(id: porte.id, elevation: 5)

        let after = try XCTUnwrap(try sh3d.snapshot.pieces.first { $0.id == porte.id })
        XCTAssertEqual(after.x, 250.0, accuracy: 1e-6)
        XCTAssertEqual(after.y, 310.0, accuracy: 1e-6)
        XCTAssertEqual(after.angle, 0.5, accuracy: 1e-6)
        XCTAssertEqual(after.width, 100.0, accuracy: 1e-6)
        XCTAssertEqual(after.depth, 12.0, accuracy: 1e-6)
        XCTAssertEqual(after.height, 220.0, accuracy: 1e-6)
        XCTAssertEqual(after.elevation, 5.0, accuracy: 1e-6)
    }
}
