import XCTest
@testable import RoomcraftCore

final class HomeTests: XCTestCase {
    private func fixtureURL(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d") else {
            throw NSError(domain: "HomeTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name).sh3d"])
        }
        return url
    }

    func testSnapshotF1Walls() throws {
        let doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        let snap = try doc.snapshot

        XCTAssertEqual(snap.name, "f1")
        XCTAssertEqual(snap.version, 7400)
        XCTAssertEqual(snap.wallHeight, 250.0)
        XCTAssertEqual(snap.levels.count, 0)
        XCTAssertEqual(snap.walls.count, 4)
        XCTAssertEqual(snap.rooms.count, 1)
        XCTAssertEqual(snap.rooms[0].name, "Salon")
        XCTAssertEqual(snap.rooms[0].points.count, 4)
        XCTAssertEqual(snap.rooms[0].points[1], PlanPoint(400, 0))
        XCTAssertTrue(snap.rooms[0].floorVisible)
        XCTAssertTrue(snap.rooms[0].ceilingVisible)
        XCTAssertEqual(snap.pieces.count, 0)
        XCTAssertEqual(snap.labels.count, 0)
        XCTAssertEqual(snap.dimensionLines.count, 0)
        XCTAssertEqual(snap.polylineCount, 0)
    }

    func testSnapshotF2Furniture() throws {
        let doc = try Sh3dDocument.open(url: fixtureURL("f2-furniture"))
        let snap = try doc.snapshot

        XCTAssertEqual(snap.name, "f2")
        XCTAssertEqual(snap.walls.count, 4)
        XCTAssertEqual(snap.rooms.count, 1)
        XCTAssertEqual(snap.pieces.count, 3)

        XCTAssertEqual(snap.pieces[0].name, "Table")
        XCTAssertEqual(snap.pieces[0].kind, .furniture)
        XCTAssertEqual(snap.pieces[0].x, 200.0)
        XCTAssertEqual(snap.pieces[0].y, 150.0)
        XCTAssertEqual(snap.pieces[0].model, "0/cube.obj")
        XCTAssertEqual(snap.pieces[0].groupPath, [])

        XCTAssertEqual(snap.pieces[1].name, "Armoire")
        XCTAssertEqual(snap.pieces[1].kind, .furniture)
        XCTAssertEqual(snap.pieces[1].angle, 1.5707964, accuracy: 1e-6)

        XCTAssertEqual(snap.pieces[2].name, "Porte")
        XCTAssertEqual(snap.pieces[2].kind, .doorOrWindow)
        XCTAssertEqual(snap.pieces[2].width, 90.0)
        XCTAssertEqual(snap.pieces[2].height, 210.0)
    }

    func testSnapshotF3LevelsAndLeftBaseboard() throws {
        let doc = try Sh3dDocument.open(url: fixtureURL("f3-levels"))
        let snap = try doc.snapshot

        XCTAssertEqual(snap.name, "f3")
        XCTAssertEqual(snap.levels.count, 2)
        XCTAssertEqual(snap.levels[0].name, "RDC")
        XCTAssertEqual(snap.levels[0].elevation, 0.0)
        XCTAssertEqual(snap.levels[0].floorThickness, 12.0)
        XCTAssertEqual(snap.levels[0].height, 250.0)
        XCTAssertEqual(snap.levels[1].name, "Etage")
        XCTAssertEqual(snap.levels[1].elevation, 262.0)

        XCTAssertEqual(snap.walls.count, 8)
        XCTAssertEqual(snap.walls[0].level, snap.levels[0].id)
        XCTAssertEqual(snap.walls[4].level, snap.levels[1].id)

        let leftBB = try XCTUnwrap(snap.walls[0].leftBaseboard)
        XCTAssertEqual(leftBB.thickness, 1.0)
        XCTAssertEqual(leftBB.height, 8.0)
        XCTAssertEqual(leftBB.color, 0x00FFFFFF)
        XCTAssertFalse(leftBB.texture)
        XCTAssertNil(snap.walls[0].rightBaseboard)

        XCTAssertEqual(snap.labels.count, 1)
        XCTAssertEqual(snap.labels[0].text, "Cuisine")
        XCTAssertEqual(snap.labels[0].x, 200.0)
        XCTAssertEqual(snap.labels[0].y, 150.0)

        XCTAssertEqual(snap.dimensionLines.count, 1)
        XCTAssertEqual(snap.dimensionLines[0].offset, -30.0)
    }

    func testSnapshotGroupsLightPolylineAndErrors() throws {
        let xmlStr = """
        <?xml version='1.0'?>
        <home version='7400' name='Test'>
          <furnitureGroup id='g1' name='Outer' level='lvl1'>
            <furnitureGroup id='g2' name='Inner'>
              <light id='l1' name='Lamp' x='10.0' y='20.0' width='30.0' depth='30.0' height='40.0' color='FF112233' visible='false' modelMirrored='true'/>
            </furnitureGroup>
            <pieceOfFurniture id='p1' name='Chair' level='lvl2' x='50.0' y='60.0' width='45.0' depth='45.0' height='80.0'/>
          </furnitureGroup>
          <wall id='w1' xStart='0' yStart='0' xEnd='100' yEnd='0' thickness='10'>
            <baseboard attribute='rightSideBaseboard' thickness='2' height='12' color='FFABCDEF'>
              <texture name='wood' width='10' height='10' image='0/wood.png'/>
            </baseboard>
          </wall>
          <room id='r1' floorVisible='false' ceilingVisible='false' floorColor='FF010203'>
            <point x='0' y='0'/><point x='100' y='0'/><point x='100' y='100'/>
          </room>
          <polyline id='pl1'><point x='0' y='0'/><point x='10' y='10'/></polyline>
          <polyline id='pl2'><point x='1' y='1'/><point x='2' y='2'/></polyline>
        </home>
        """
        let doc = try XMLCodec.parse(Data(xmlStr.utf8))
        let snap = try HomeSnapshot(xml: doc)

        XCTAssertEqual(snap.pieces.count, 2)
        XCTAssertEqual(snap.pieces[0].id, "l1")
        XCTAssertEqual(snap.pieces[0].kind, .light)
        XCTAssertEqual(snap.pieces[0].level, "lvl1")
        XCTAssertEqual(snap.pieces[0].groupPath, ["g1", "g2"])
        XCTAssertEqual(snap.pieces[0].color, 0xFF112233)
        XCTAssertFalse(snap.pieces[0].visible)
        XCTAssertTrue(snap.pieces[0].modelMirrored)

        XCTAssertEqual(snap.pieces[1].id, "p1")
        XCTAssertEqual(snap.pieces[1].level, "lvl2")
        XCTAssertEqual(snap.pieces[1].groupPath, ["g1"])

        XCTAssertEqual(snap.walls[0].rightBaseboard, HomeBaseboard(thickness: 2, height: 12, color: 0xFFABCDEF, texture: true))
        XCTAssertFalse(snap.rooms[0].floorVisible)
        XCTAssertFalse(snap.rooms[0].ceilingVisible)
        XCTAssertEqual(snap.rooms[0].floorColor, 0xFF010203)
        XCTAssertEqual(snap.polylineCount, 2)

        let notHome = try XMLCodec.parse(Data("<other/>".utf8))
        XCTAssertThrowsError(try HomeSnapshot(xml: notHome)) { error in
            XCTAssertEqual(error as? HomeError, .notAHome)
        }

        let badAttr = try XMLCodec.parse(Data("<home><wall id='w1' xStart='nope' yStart='0' xEnd='10' yEnd='0' thickness='10'/></home>".utf8))
        XCTAssertThrowsError(try HomeSnapshot(xml: badAttr)) { error in
            XCTAssertEqual(error as? HomeError, .badAttribute(elementId: "w1", attribute: "xStart"))
        }
    }

    func testMoveAndResizePiece() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f2-furniture"))
        let table = try XCTUnwrap(doc.snapshot.pieces.first(where: { $0.name == "Table" }))

        try doc.home.movePiece(id: table.id, x: 310.5, y: 220.25, angle: 0.5)
        try doc.home.resizePiece(id: table.id, width: 140, depth: 90, height: 78)

        let updated = try XCTUnwrap(doc.snapshot.pieces.first(where: { $0.id == table.id }))
        XCTAssertEqual(updated.x, 310.5, accuracy: 1e-4)
        XCTAssertEqual(updated.y, 220.25, accuracy: 1e-4)
        XCTAssertEqual(updated.angle, 0.5, accuracy: 1e-4)
        XCTAssertEqual(updated.width, 140, accuracy: 1e-4)
        XCTAssertEqual(updated.depth, 90, accuracy: 1e-4)
        XCTAssertEqual(updated.height, 78, accuracy: 1e-4)
    }

    func testMoveWallAndRenameRoom() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        let snap = try doc.snapshot
        let wallId = snap.walls[0].id
        let roomId = snap.rooms[0].id

        try doc.home.moveWall(id: wallId, start: PlanPoint(10, 20), end: PlanPoint(410, 20))
        try doc.home.renameRoom(id: roomId, name: "Sejour")

        var after = try doc.snapshot
        XCTAssertEqual(after.walls[0].start, PlanPoint(10, 20))
        XCTAssertEqual(after.walls[0].end, PlanPoint(410, 20))
        XCTAssertEqual(after.rooms[0].name, "Sejour")

        try doc.home.renameRoom(id: roomId, name: nil)
        after = try doc.snapshot
        XCTAssertNil(after.rooms[0].name)
    }

    func testSetBaseboardCreateUpdateAndRemove() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f3-levels"))
        let wallId = try doc.snapshot.walls[0].id

        // Add new right baseboard
        try doc.home.setBaseboard(wallId: wallId, side: .right, HomeBaseboard(thickness: 1.5, height: 10, color: 0xFFFF0000))
        var wallEl = try XCTUnwrap(doc.home.element(id: wallId))
        XCTAssertEqual(wallEl.childElements.last?.name, "baseboard")
        XCTAssertEqual(wallEl.childElements.last?.attribute("attribute"), "rightSideBaseboard")
        XCTAssertEqual(wallEl.childElements.last?.attribute("color"), "FFFF0000")

        // Attach extra attribute & texture child to left baseboard, then update in place
        try doc.home.updateElement(id: wallId) { wall in
            let idx = wall.children.firstIndex {
                if case .element(let el) = $0 { return el.name == "baseboard" && el.attribute("attribute") == "leftSideBaseboard" }
                return false
            }!
            if case .element(var bb) = wall.children[idx] {
                bb.setAttribute("customAttr", "keepMe")
                bb.children.append(.element(XElement(name: "texture", attributes: [XAttribute("name", "oak"), XAttribute("width", "10"), XAttribute("height", "10"), XAttribute("image", "0/oak.png")])))
                wall.children[idx] = .element(bb)
            }
        }

        try doc.home.setBaseboard(wallId: wallId, side: .left, HomeBaseboard(thickness: 2.5, height: 12, color: nil))
        wallEl = try XCTUnwrap(doc.home.element(id: wallId))
        let leftEl = try XCTUnwrap(wallEl.elements(named: "baseboard").first(where: { $0.attribute("attribute") == "leftSideBaseboard" }))
        XCTAssertEqual(leftEl.attribute("thickness"), "2.5")
        XCTAssertEqual(leftEl.attribute("height"), "12.0")
        XCTAssertNil(leftEl.attribute("color"))
        XCTAssertEqual(leftEl.attribute("customAttr"), "keepMe")
        XCTAssertEqual(leftEl.elements(named: "texture").count, 1)

        // Remove right baseboard
        try doc.home.setBaseboard(wallId: wallId, side: .right, nil)
        let finalSnap = try doc.snapshot
        XCTAssertNil(finalSnap.walls[0].rightBaseboard)
        XCTAssertNotNil(finalSnap.walls[0].leftBaseboard)
    }

    func testUnknownIdThrows() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        let badId = "nonexistent-id"

        XCTAssertNil(doc.home.element(id: badId))
        XCTAssertThrowsError(try doc.home.updateElement(id: badId) { _ in }) { XCTAssertEqual($0 as? HomeError, .unknownId(badId)) }
        XCTAssertThrowsError(try doc.home.movePiece(id: badId, x: 0, y: 0)) { XCTAssertEqual($0 as? HomeError, .unknownId(badId)) }
        XCTAssertThrowsError(try doc.home.resizePiece(id: badId, width: 1, depth: 1, height: 1)) { XCTAssertEqual($0 as? HomeError, .unknownId(badId)) }
        XCTAssertThrowsError(try doc.home.moveWall(id: badId, start: PlanPoint(0, 0), end: PlanPoint(1, 0))) { XCTAssertEqual($0 as? HomeError, .unknownId(badId)) }
        XCTAssertThrowsError(try doc.home.setBaseboard(wallId: badId, side: .left, nil)) { XCTAssertEqual($0 as? HomeError, .unknownId(badId)) }
        XCTAssertThrowsError(try doc.home.renameRoom(id: badId, name: "X")) { XCTAssertEqual($0 as? HomeError, .unknownId(badId)) }
    }

    func testUnknownAttributesAndChildrenPreservedAfterEdit() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f2-furniture"))
        let table = try XCTUnwrap(doc.snapshot.pieces.first(where: { $0.name == "Table" }))
        let wallId = try doc.snapshot.walls[0].id

        try doc.home.updateElement(id: table.id) { el in
            el.setAttribute("roomcraftTag", "keep-attr")
            el.children.append(.element(XElement(name: "roomcraftExtra", attributes: [XAttribute("k", "v")])))
        }
        try doc.home.updateElement(id: wallId) { el in
            el.setAttribute("roomcraftWall", "123")
            el.children.append(.element(XElement(name: "customWallNode")))
        }

        try doc.home.movePiece(id: table.id, x: 180, y: 120)
        try doc.home.moveWall(id: wallId, start: PlanPoint(5, 5), end: PlanPoint(405, 5))

        let serialized = XMLCodec.serialize(doc.home)
        let reparsed = try XMLCodec.parse(serialized)

        let tableEl = try XCTUnwrap(reparsed.element(id: table.id))
        XCTAssertEqual(tableEl.attribute("roomcraftTag"), "keep-attr")
        XCTAssertEqual(tableEl.elements(named: "roomcraftExtra").first?.attribute("k"), "v")

        let wallEl = try XCTUnwrap(reparsed.element(id: wallId))
        XCTAssertEqual(wallEl.attribute("roomcraftWall"), "123")
        XCTAssertEqual(wallEl.elements(named: "customWallNode").count, 1)
    }
}
