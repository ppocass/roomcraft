import XCTest
@testable import RoomcraftCore

final class HomeCreationTests: XCTestCase {
    private func openFixture(_ name: String) throws -> Sh3dDocument {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d")
        )
        return try Sh3dDocument.open(url: url)
    }

    private func emptyHomeDoc() throws -> XDocument {
        let xml = "<?xml version='1.0'?><home version='7400' name='Empty' wallHeight='250.0'/>"
        return try XMLCodec.parse(Data(xml.utf8))
    }

    private func wallInputs(from snap: HomeSnapshot) -> [WallGeometryInput] {
        snap.walls.map { w in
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
    }

    func testInsertionOrderSH3D() throws {
        var doc = try emptyHomeDoc()
        doc.root.children.append(.element(XElement(name: "level", attributes: [XAttribute("id", "lvl-1"), XAttribute("name", "RDC"), XAttribute("elevation", "0.0"), XAttribute("floorThickness", "12.0"), XAttribute("height", "250.0")])))
        doc.root.children.append(.element(XElement(name: "pieceOfFurniture", attributes: [XAttribute("id", "piece-1"), XAttribute("name", "Chair"), XAttribute("x", "10.0"), XAttribute("y", "10.0"), XAttribute("width", "40.0"), XAttribute("depth", "40.0"), XAttribute("height", "80.0")])))
        doc.root.children.append(.element(XElement(name: "polyline", attributes: [XAttribute("id", "poly-1")])))

        let labelId = try doc.addLabel(text: "Salon", at: PlanPoint(100, 100))
        let dimId = try doc.addDimensionLine(start: PlanPoint(0, 0), end: PlanPoint(100, 0), offset: -20)
        let roomId = try doc.addRoom(points: [PlanPoint(0, 0), PlanPoint(100, 0), PlanPoint(100, 100)], name: "R1")
        let wallId = try doc.addWall(NewWall(start: PlanPoint(0, 0), end: PlanPoint(100, 0), thickness: 10))
        let wallId2 = try doc.addWall(NewWall(start: PlanPoint(100, 0), end: PlanPoint(100, 100), thickness: 10))

        XCTAssertTrue(labelId.hasPrefix("label-"))
        XCTAssertTrue(dimId.hasPrefix("dimensionLine-"))
        XCTAssertTrue(roomId.hasPrefix("room-"))
        XCTAssertTrue(wallId.hasPrefix("wall-"))
        XCTAssertTrue(wallId2.hasPrefix("wall-"))

        let names = doc.root.childElements.map { $0.name }
        XCTAssertEqual(names, ["level", "pieceOfFurniture", "wall", "wall", "room", "polyline", "dimensionLine", "label"])
    }

    func testAddWallReciprocalJoins() throws {
        var doc = try emptyHomeDoc()
        let w1 = try doc.addWall(NewWall(start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10))
        let w2 = try doc.addWall(NewWall(start: PlanPoint(400, 0.2), end: PlanPoint(400, 300), thickness: 10), joinStartTo: w1)
        let w3 = try doc.addWall(NewWall(start: PlanPoint(0, 300), end: PlanPoint(0.3, 0), thickness: 10), joinEndTo: w1)

        let snap = try HomeSnapshot(xml: doc)
        let byId = Dictionary(uniqueKeysWithValues: snap.walls.map { ($0.id, $0) })

        XCTAssertEqual(byId[w1]?.wallAtEnd, w2)
        XCTAssertEqual(byId[w2]?.wallAtStart, w1)
        XCTAssertEqual(byId[w1]?.wallAtStart, w3)
        XCTAssertEqual(byId[w3]?.wallAtEnd, w1)
    }

    func testAddWallBadJoinThrowsAndLeavesDocUnchanged() throws {
        var doc = try emptyHomeDoc()
        let w1 = try doc.addWall(NewWall(start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10))
        let snapshotBefore = doc

        XCTAssertThrowsError(try doc.addWall(NewWall(start: PlanPoint(10, 10), end: PlanPoint(10, 100), thickness: 10), joinStartTo: w1)) { err in
            guard case HomeError.badAttribute = err else {
                XCTFail("Expected HomeError.badAttribute, got \(err)")
                return
            }
        }
        XCTAssertEqual(doc, snapshotBefore)

        XCTAssertThrowsError(try doc.addWall(NewWall(start: PlanPoint(0, 0), end: PlanPoint(0, 100), thickness: 10), joinStartTo: "wall-missing")) { err in
            XCTAssertEqual(err as? HomeError, .unknownId("wall-missing"))
        }
        XCTAssertEqual(doc, snapshotBefore)
    }

    func testAddWallsOpenAndClosed() throws {
        var openDoc = try emptyHomeDoc()
        let openIds = try openDoc.addWalls(
            points: [PlanPoint(0, 0), PlanPoint(200, 0), PlanPoint(200, 150)],
            closed: false,
            thickness: 12,
            height: 240,
            level: "lvl-1"
        )
        XCTAssertEqual(openIds.count, 2)
        let openSnap = try HomeSnapshot(xml: openDoc)
        XCTAssertEqual(openSnap.walls.count, 2)
        XCTAssertNil(openSnap.walls[0].wallAtStart)
        XCTAssertEqual(openSnap.walls[0].wallAtEnd, openIds[1])
        XCTAssertEqual(openSnap.walls[1].wallAtStart, openIds[0])
        XCTAssertNil(openSnap.walls[1].wallAtEnd)
        XCTAssertEqual(openSnap.walls[0].height, 240)
        XCTAssertEqual(openSnap.walls[0].level, "lvl-1")

        var closedDoc = try emptyHomeDoc()
        let closedIds = try closedDoc.addWalls(
            points: [PlanPoint(0, 0), PlanPoint(400, 0), PlanPoint(400, 300), PlanPoint(0, 300)],
            closed: true,
            thickness: 10
        )
        XCTAssertEqual(closedIds.count, 4)
        let closedSnap = try HomeSnapshot(xml: closedDoc)
        for i in 0..<4 {
            let prev = closedIds[(i + 3) % 4]
            let next = closedIds[(i + 1) % 4]
            XCTAssertEqual(closedSnap.walls[i].wallAtStart, prev)
            XCTAssertEqual(closedSnap.walls[i].wallAtEnd, next)
            XCTAssertNil(closedSnap.walls[i].height)
        }
    }

    func testAddWallsTooFewPointsThrows() throws {
        var doc = try emptyHomeDoc()
        let before = doc
        XCTAssertThrowsError(try doc.addWalls(points: [PlanPoint(0, 0), PlanPoint(100, 0)], closed: true, thickness: 10))
        XCTAssertEqual(doc, before)
        XCTAssertThrowsError(try doc.addWalls(points: [PlanPoint(0, 0)], closed: false, thickness: 10))
        XCTAssertEqual(doc, before)
    }

    func testAddRoomAttributesAndPoints() throws {
        var doc = try emptyHomeDoc()
        let pts = [PlanPoint(5, 5), PlanPoint(395, 5), PlanPoint(395, 295), PlanPoint(5, 295)]
        let id = try doc.addRoom(points: pts, name: "Cuisine", level: "lvl-1")
        XCTAssertTrue(id.hasPrefix("room-"))

        let roomEl = try XCTUnwrap(doc.element(id: id))
        XCTAssertEqual(roomEl.name, "room")
        XCTAssertEqual(roomEl.attribute("level"), "lvl-1")
        XCTAssertEqual(roomEl.attribute("name"), "Cuisine")
        XCTAssertEqual(roomEl.elements(named: "point").count, 4)

        let snap = try HomeSnapshot(xml: doc)
        XCTAssertEqual(snap.rooms.count, 1)
        XCTAssertEqual(snap.rooms[0].points, pts)

        let before = doc
        XCTAssertThrowsError(try doc.addRoom(points: [PlanPoint(0, 0), PlanPoint(10, 0)]))
        XCTAssertEqual(doc, before)
    }

    func testAddDimensionLineAndLabel() throws {
        var doc = try emptyHomeDoc()
        let dimId = try doc.addDimensionLine(start: PlanPoint(0, 0), end: PlanPoint(400, 0), offset: -30, level: "lvl-0")
        let labelId = try doc.addLabel(text: "Entree", at: PlanPoint(150, 80), level: "lvl-0")

        XCTAssertTrue(dimId.hasPrefix("dimensionLine-"))
        XCTAssertTrue(labelId.hasPrefix("label-"))

        let snap = try HomeSnapshot(xml: doc)
        XCTAssertEqual(snap.dimensionLines.count, 1)
        XCTAssertEqual(snap.dimensionLines[0].start, PlanPoint(0, 0))
        XCTAssertEqual(snap.dimensionLines[0].end, PlanPoint(400, 0))
        XCTAssertEqual(snap.dimensionLines[0].offset, -30)
        XCTAssertEqual(snap.dimensionLines[0].level, "lvl-0")

        XCTAssertEqual(snap.labels.count, 1)
        XCTAssertEqual(snap.labels[0].text, "Entree")
        XCTAssertEqual(snap.labels[0].x, 150)
        XCTAssertEqual(snap.labels[0].y, 80)
        XCTAssertEqual(snap.labels[0].level, "lvl-0")
    }

    func testSetPieceElevationAndUnknownId() throws {
        var sh3d = try openFixture("f2-furniture")
        let snap0 = try sh3d.snapshot
        let table = try XCTUnwrap(snap0.pieces.first { $0.name == "Table" })

        try sh3d.home.setPieceElevation(id: table.id, elevation: 42.5)
        let snap1 = try sh3d.snapshot
        let updated = try XCTUnwrap(snap1.pieces.first { $0.id == table.id })
        XCTAssertEqual(updated.elevation, 42.5)

        let before = sh3d.home
        XCTAssertThrowsError(try sh3d.home.setPieceElevation(id: "piece-does-not-exist", elevation: 10)) { err in
            XCTAssertEqual(err as? HomeError, .unknownId("piece-does-not-exist"))
        }
        XCTAssertEqual(sh3d.home, before)
    }

    func testDeleteElementsClearsWallJoinsAndSupportsGroupsAndDuplicates() throws {
        var sh3d = try openFixture("f1-walls")
        let snap0 = try sh3d.snapshot
        let w0 = snap0.walls[0].id
        let w1 = snap0.walls[1].id
        let w3 = snap0.walls[3].id

        try sh3d.home.deleteElements([w0, w0])
        let snap1 = try sh3d.snapshot
        XCTAssertEqual(snap1.walls.count, 3)
        XCTAssertNil(sh3d.home.element(id: w0))

        let wall1 = try XCTUnwrap(snap1.walls.first { $0.id == w1 })
        let wall3 = try XCTUnwrap(snap1.walls.first { $0.id == w3 })
        XCTAssertNil(wall1.wallAtStart)
        XCTAssertNil(wall3.wallAtEnd)

        let xmlWithGroup = """
        <?xml version='1.0'?>
        <home version='7400'>
          <furnitureGroup id='grp-1' name='Group' x='50.0' y='50.0'>
            <pieceOfFurniture id='p-1' name='A' x='40.0' y='50.0' width='20.0' depth='20.0' height='20.0'/>
            <pieceOfFurniture id='p-2' name='B' x='60.0' y='50.0' width='20.0' depth='20.0' height='20.0'/>
          </furnitureGroup>
        </home>
        """
        var doc = try XMLCodec.parse(Data(xmlWithGroup.utf8))
        let beforeErr = doc
        XCTAssertThrowsError(try doc.deleteElements(["p-1", "missing"])) { err in
            XCTAssertEqual(err as? HomeError, .unknownId("missing"))
        }
        XCTAssertEqual(doc, beforeErr)

        try doc.deleteElements(["p-1"])
        XCTAssertNil(doc.element(id: "p-1"))
        XCTAssertNotNil(doc.element(id: "p-2"))
    }

    func testDuplicateGroupGeneratesFreshChildIdsAndMoves() throws {
        let xml = """
        <?xml version='1.0'?>
        <home version='7400'>
          <furnitureGroup id='furnitureGroup-orig' name='Salon' x='100.0' y='100.0'>
            <furnitureGroup id='furnitureGroup-inner' name='Inner' x='110.0' y='100.0'>
              <light id='light-orig' name='Lamp' x='110.0' y='100.0' width='20.0' depth='20.0' height='40.0'/>
            </furnitureGroup>
            <pieceOfFurniture id='pieceOfFurniture-orig' name='Sofa' x='90.0' y='100.0' width='80.0' depth='50.0' height='70.0'/>
          </furnitureGroup>
        </home>
        """
        var doc = try XMLCodec.parse(Data(xml.utf8))
        let newIds = try doc.duplicateElements(["furnitureGroup-orig"], dx: 50, dy: -20)
        XCTAssertEqual(newIds.count, 1)
        let dupGroupId = newIds[0]
        XCTAssertNotEqual(dupGroupId, "furnitureGroup-orig")
        XCTAssertTrue(dupGroupId.hasPrefix("furnitureGroup-"))

        let dupGroup = try XCTUnwrap(doc.element(id: dupGroupId))
        XCTAssertEqual(sh3dParseNumber(dupGroup.attribute("x")), 150.0)
        XCTAssertEqual(sh3dParseNumber(dupGroup.attribute("y")), 80.0)

        let snap = try HomeSnapshot(xml: doc)
        XCTAssertEqual(snap.pieces.count, 4)

        let origIds = Set(["furnitureGroup-orig", "furnitureGroup-inner", "light-orig", "pieceOfFurniture-orig"])
        let dupPieces = snap.pieces.filter { $0.groupPath.first == dupGroupId }
        XCTAssertEqual(dupPieces.count, 2)
        for p in dupPieces {
            XCTAssertFalse(origIds.contains(p.id))
            for gid in p.groupPath {
                XCTAssertFalse(origIds.contains(gid))
            }
        }
        let dupLamp = try XCTUnwrap(dupPieces.first { $0.name == "Lamp" })
        XCTAssertEqual(dupLamp.x, 160.0)
        XCTAssertEqual(dupLamp.y, 80.0)
        let dupSofa = try XCTUnwrap(dupPieces.first { $0.name == "Sofa" })
        XCTAssertEqual(dupSofa.x, 140.0)
        XCTAssertEqual(dupSofa.y, 80.0)
    }

    func testDuplicateTwoJoinedWallsKeepsInternalJoinAndDropsExternal() throws {
        var doc = try emptyHomeDoc()
        let wallIds = try doc.addWalls(
            points: [PlanPoint(0, 0), PlanPoint(200, 0), PlanPoint(200, 200), PlanPoint(0, 200)],
            closed: false,
            thickness: 10
        )
        let w1 = wallIds[0]
        let w2 = wallIds[1]

        let dupIds = try doc.duplicateElements([w1, w2], dx: 500, dy: 100)
        XCTAssertEqual(dupIds.count, 2)
        let d1 = dupIds[0]
        let d2 = dupIds[1]

        let snap = try HomeSnapshot(xml: doc)
        let byId = Dictionary(uniqueKeysWithValues: snap.walls.map { ($0.id, $0) })
        let dw1 = try XCTUnwrap(byId[d1])
        let dw2 = try XCTUnwrap(byId[d2])

        XCTAssertEqual(dw1.start, PlanPoint(500, 100))
        XCTAssertEqual(dw1.end, PlanPoint(700, 100))
        XCTAssertEqual(dw2.start, PlanPoint(700, 100))
        XCTAssertEqual(dw2.end, PlanPoint(700, 300))

        XCTAssertNil(dw1.wallAtStart)
        XCTAssertEqual(dw1.wallAtEnd, d2)
        XCTAssertEqual(dw2.wallAtStart, d1)
        XCTAssertNil(dw2.wallAtEnd)
    }

    func testCopyAndPasteFragmentRoundTrip() throws {
        var src = try emptyHomeDoc()
        let wIds = try src.addWalls(
            points: [PlanPoint(0, 0), PlanPoint(100, 0), PlanPoint(100, 100)],
            closed: false,
            thickness: 10,
            level: "lvl-src"
        )
        let roomId = try src.addRoom(
            points: [PlanPoint(0, 0), PlanPoint(100, 0), PlanPoint(100, 100)],
            name: "Coin",
            level: "lvl-src"
        )

        let fragment = try src.copyFragment([wIds[0], wIds[1], roomId])
        XCTAssertTrue(fragment.contains("<roomcraftClipboard version=\"1\">"))

        var dst = try emptyHomeDoc()
        let pastedIds = try dst.pasteFragment(fragment, dx: 250, dy: 50, level: "lvl-dst")
        XCTAssertEqual(pastedIds.count, 3)
        XCTAssertNotEqual(pastedIds[0], wIds[0])
        XCTAssertNotEqual(pastedIds[1], wIds[1])
        XCTAssertNotEqual(pastedIds[2], roomId)

        let snap = try HomeSnapshot(xml: dst)
        XCTAssertEqual(snap.walls.count, 2)
        XCTAssertEqual(snap.rooms.count, 1)
        XCTAssertEqual(snap.walls[0].level, "lvl-dst")
        XCTAssertEqual(snap.walls[0].wallAtEnd, pastedIds[1])
        XCTAssertEqual(snap.walls[1].wallAtStart, pastedIds[0])
        XCTAssertEqual(snap.walls[0].start, PlanPoint(250, 50))
        XCTAssertEqual(snap.rooms[0].level, "lvl-dst")
        XCTAssertEqual(snap.rooms[0].points[0], PlanPoint(250, 50))

        // Paste with level == nil removes level attribute
        let pastedNoLevel = try dst.pasteFragment(fragment, dx: 0, dy: 0, level: nil)
        XCTAssertNil(dst.element(id: pastedNoLevel[0])?.attribute("level"))
        XCTAssertNil(dst.element(id: pastedNoLevel[2])?.attribute("level"))
    }

    func testPasteInvalidFragmentThrowsAndLeavesDocUnchanged() throws {
        var doc = try emptyHomeDoc()
        _ = try doc.addLabel(text: "Keep", at: PlanPoint(10, 10))
        let before = doc

        XCTAssertThrowsError(try doc.pasteFragment("<unclosed>", dx: 0, dy: 0, level: nil)) { err in
            XCTAssertTrue(err is XMLCodecError)
        }
        XCTAssertEqual(doc, before)

        XCTAssertThrowsError(try doc.pasteFragment("<home version='7400'/>", dx: 0, dy: 0, level: nil)) { err in
            XCTAssertEqual(err as? HomeError, .notAHome)
        }
        XCTAssertEqual(doc, before)

        XCTAssertThrowsError(try doc.copyFragment(["unknown-id"])) { err in
            XCTAssertEqual(err as? HomeError, .unknownId("unknown-id"))
        }
        XCTAssertEqual(doc, before)
    }

    func testRoomDetectionF1InteriorRectangle() throws {
        let doc = try openFixture("f1-walls")
        let snap = try doc.snapshot
        let poly = try XCTUnwrap(RoomDetection.roomPolygon(at: PlanPoint(200, 150), walls: wallInputs(from: snap)))

        XCTAssertEqual(poly.count, 4)
        XCTAssertGreaterThan(Polygon2D.signedArea(poly), 0)
        XCTAssertEqual(Polygon2D.area(poly), 113_100, accuracy: 0.01)

        let expected = [PlanPoint(5, 5), PlanPoint(395, 5), PlanPoint(395, 295), PlanPoint(5, 295)]
        for exp in expected {
            XCTAssertTrue(
                poly.contains(where: { hypot($0.x - exp.x, $0.y - exp.y) < 0.01 }),
                "Missing corner \(exp) in \(poly)"
            )
        }
    }

    func testRoomDetectionF4Pentagon() throws {
        let doc = try openFixture("f4-angles")
        let snap = try doc.snapshot
        let poly = try XCTUnwrap(RoomDetection.roomPolygon(at: PlanPoint(300, 200), walls: wallInputs(from: snap)))

        XCTAssertEqual(poly.count, 5)
        XCTAssertGreaterThan(Polygon2D.signedArea(poly), 0)
        let centerlineArea = 231_250.0
        let area = Polygon2D.area(poly)
        XCTAssertGreaterThan(area, 0.9 * centerlineArea)
        XCTAssertLessThan(area, centerlineArea)
    }

    func testRoomDetectionPointInsideWallReturnsNil() throws {
        let doc = try openFixture("f1-walls")
        let snap = try doc.snapshot
        let walls = wallInputs(from: snap)

        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(200, 0), walls: walls))
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(0, 150), walls: walls))
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(5, 150), walls: walls))
    }

    func testRoomDetectionPointOutsideOrUnclosedReturnsNil() throws {
        let f1Snap = try openFixture("f1-walls").snapshot
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(2000, 2000), walls: wallInputs(from: f1Snap)))
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(-50, 150), walls: wallInputs(from: f1Snap)))

        let f4Snap = try openFixture("f4-angles").snapshot
        let f4Walls = wallInputs(from: f4Snap)
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(300, 900), walls: f4Walls))
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(650, 650), walls: f4Walls))

        // Open 3-wall U-shape
        var uDoc = try emptyHomeDoc()
        _ = try uDoc.addWalls(
            points: [PlanPoint(0, 0), PlanPoint(200, 0), PlanPoint(200, 200), PlanPoint(0, 200)],
            closed: false,
            thickness: 10
        )
        let uSnap = try HomeSnapshot(xml: uDoc)
        XCTAssertNil(RoomDetection.roomPolygon(at: PlanPoint(100, 100), walls: wallInputs(from: uSnap)))
    }

    func testRoomDetectionTwoAdjacentRoomsRemovesCollinear() throws {
        var doc = try emptyHomeDoc()
        _ = try doc.addWalls(
            points: [PlanPoint(0, 0), PlanPoint(600, 0), PlanPoint(600, 300), PlanPoint(0, 300)],
            closed: true,
            thickness: 10
        )
        // Dividing wall down the middle (unjoined T-junctions at top/bottom)
        _ = try doc.addWall(NewWall(start: PlanPoint(300, 0), end: PlanPoint(300, 300), thickness: 10))

        let walls = wallInputs(from: try HomeSnapshot(xml: doc))
        let leftRoom = try XCTUnwrap(RoomDetection.roomPolygon(at: PlanPoint(150, 150), walls: walls))
        let rightRoom = try XCTUnwrap(RoomDetection.roomPolygon(at: PlanPoint(450, 150), walls: walls))

        XCTAssertEqual(leftRoom.count, 4)
        XCTAssertEqual(rightRoom.count, 4)
        // (5,5)-(295,295) = 290 * 290 = 84100
        XCTAssertEqual(Polygon2D.area(leftRoom), 84_100, accuracy: 0.01)
        // (305,5)-(595,295) = 290 * 290 = 84100
        XCTAssertEqual(Polygon2D.area(rightRoom), 84_100, accuracy: 0.01)
    }
}
