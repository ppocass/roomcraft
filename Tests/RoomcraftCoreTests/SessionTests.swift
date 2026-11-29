import XCTest
@testable import RoomcraftCore

private struct TestSessionError: Error {}

final class SessionTests: XCTestCase {
    private func fixtureURL(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d") else {
            throw NSError(domain: "SessionTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name).sh3d"])
        }
        return url
    }

    private func makeSession(_ name: String = "f2-furniture") throws -> HomeSession {
        try HomeSession.open(url: fixtureURL(name))
    }

    private func makeTempURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("roomcraft-session-test-\(UUID().uuidString).sh3d")
    }

    private func callTool(
        _ server: MCPServer,
        name: String,
        arguments: [String: JSONValue] = [:],
        id: Int = 1,
        expectError: Bool = false
    ) async throws -> JSONValue {
        let req: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "id": .number(Double(id)),
            "method": .string("tools/call"),
            "params": .object([
                "name": .string(name),
                "arguments": .object(arguments)
            ])
        ])
        let encoder = JSONEncoder()
        let reqData = try encoder.encode(req)
        let rawResp = await server.handle(reqData)
        let respData = try XCTUnwrap(rawResp)
        let resp = try JSONDecoder().decode(JSONValue.self, from: respData)
        let result = try XCTUnwrap(resp["result"])
        let isError: Bool
        if case .bool(let b)? = result["isError"] { isError = b } else { isError = false }
        XCTAssertEqual(isError, expectError, "Tool \(name) unexpected isError=\(isError): \(result)")
        guard case .array(let content)? = result["content"], let first = content.first,
              let text = first["text"]?.stringValue else {
            XCTFail("Missing text content in \(result)")
            return .null
        }
        if expectError {
            return .string(text)
        }
        return try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }

    func testApplyUndoRedoAndLabels() async throws {
        let session = try makeSession()
        let snap0 = try await session.snapshot()
        let table = try XCTUnwrap(snap0.pieces.first(where: { $0.name == "Table" }))

        var canUndo = await session.canUndo
        var canRedo = await session.canRedo
        XCTAssertFalse(canUndo)
        XCTAssertFalse(canRedo)

        let changed = try await session.apply("Deplacer Table") { doc in
            try doc.movePiece(id: table.id, x: table.x + 25, y: table.y)
        }
        XCTAssertTrue(changed)
        canUndo = await session.canUndo
        let undoLabel = await session.undoLabel
        XCTAssertTrue(canUndo)
        XCTAssertEqual(undoLabel, "Deplacer Table")

        let snap1 = try await session.snapshot()
        XCTAssertEqual(snap1.pieces.first(where: { $0.id == table.id })?.x ?? 0, table.x + 25, accuracy: 1e-3)

        let undone = await session.undo()
        XCTAssertTrue(undone)
        canUndo = await session.canUndo
        canRedo = await session.canRedo
        let redoLabel = await session.redoLabel
        XCTAssertFalse(canUndo)
        XCTAssertTrue(canRedo)
        XCTAssertEqual(redoLabel, "Deplacer Table")

        let snap2 = try await session.snapshot()
        XCTAssertEqual(snap2.pieces.first(where: { $0.id == table.id })?.x ?? 0, table.x, accuracy: 1e-3)

        let redone = await session.redo()
        XCTAssertTrue(redone)
        let snap3 = try await session.snapshot()
        XCTAssertEqual(snap3.pieces.first(where: { $0.id == table.id })?.x ?? 0, table.x + 25, accuracy: 1e-3)
    }

    func testApplyThrowingLeavesDocumentUnchanged() async throws {
        let session = try makeSession()
        let before = await session.document.home

        do {
            try await session.apply("Failing edit") { doc in
                doc.root.setAttribute("name", "MutatedBeforeThrow")
                throw TestSessionError()
            }
            XCTFail("Expected throw")
        } catch is TestSessionError {
            // expected
        }

        let after = await session.document.home
        let canUndo = await session.canUndo
        XCTAssertEqual(before, after)
        XCTAssertFalse(canUndo)
    }

    func testApplyNoOpDoesNotPushUndo() async throws {
        let session = try makeSession()
        let changed = try await session.apply("No-op") { _ in }
        XCTAssertFalse(changed)
        let canUndo = await session.canUndo
        XCTAssertFalse(canUndo)
    }

    func testApplyDocumentModifiesAppMetaAndUndoes() async throws {
        let session = try makeSession()
        let payload = Data("{\"tag\":1}".utf8)
        let changed = try await session.applyDocument("Set meta") { doc in
            doc.appMeta = payload
        }
        XCTAssertTrue(changed)
        let meta1 = await session.document.appMeta
        XCTAssertEqual(meta1, payload)

        _ = await session.undo()
        let meta2 = await session.document.appMeta
        XCTAssertNil(meta2)
    }

    func testChangesStreamBroadcastsRevisions() async throws {
        let session = try makeSession()
        let stream = await session.changes()

        let collector = Task<[Int], Never> {
            var collected: [Int] = []
            for await rev in stream {
                collected.append(rev)
                if collected.count == 3 { break }
            }
            return collected
        }

        let snap = try await session.snapshot()
        let table = try XCTUnwrap(snap.pieces.first(where: { $0.name == "Table" }))
        try await session.apply("Move") { doc in
            try doc.movePiece(id: table.id, x: table.x + 10, y: table.y)
        }
        _ = await session.undo()
        _ = await session.redo()

        let revs = await collector.value
        XCTAssertEqual(revs, [1, 2, 3])
    }

    func testSaveWithoutURLThrowsAndSaveToPathReopens() async throws {
        let doc = try Sh3dDocument.open(url: fixtureURL("f2-furniture"))
        let session = HomeSession(document: doc, url: nil)

        do {
            try await session.save()
            XCTFail("Expected HomeSessionError.noSaveURL")
        } catch HomeSessionError.noSaveURL {
            // expected
        }

        let tmp = makeTempURL()
        defer { try? FileManager.default.removeItem(at: tmp) }

        let snap = try await session.snapshot()
        let room = try XCTUnwrap(snap.rooms.first)
        try await session.apply("Rename") { xml in
            try xml.renameRoom(id: room.id, name: "Atelier")
        }
        try await session.save(to: tmp)
        let savedURL = await session.url
        XCTAssertEqual(savedURL, tmp)

        let reopened = try HomeSession.open(url: tmp)
        let reopenedSnap = try await reopened.snapshot()
        XCTAssertEqual(reopenedSnap.rooms.first?.name, "Atelier")
    }

    func testMCPGetSummaryAndLists() async throws {
        let session = try makeSession()
        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))

        let summary = try await callTool(server, name: "get_summary")
        XCTAssertEqual(summary["walls"], .number(4))
        XCTAssertEqual(summary["furniture"], .number(3))
        XCTAssertEqual(summary["rooms"], .number(1))
        XCTAssertEqual(summary["canUndo"], .bool(false))
        XCTAssertEqual(summary["canRedo"], .bool(false))

        let levels = try await callTool(server, name: "list_levels")
        guard case .array(let levelArr)? = levels["levels"] else {
            return XCTFail("Expected levels array")
        }
        XCTAssertEqual(Double(levelArr.count), summary["levels"]?.numberValue)

        let walls = try await callTool(server, name: "list_walls")
        guard case .array(let wallArr)? = walls["walls"] else {
            return XCTFail("Expected walls array")
        }
        XCTAssertEqual(wallArr.count, 4)
        XCTAssertNotNil(wallArr[0]["length"]?.numberValue)

        let rooms = try await callTool(server, name: "list_rooms")
        guard case .array(let roomArr)? = rooms["rooms"] else {
            return XCTFail("Expected rooms array")
        }
        XCTAssertEqual(roomArr.count, 1)
        XCTAssertGreaterThan(roomArr[0]["area"]?.numberValue ?? 0, 0)

        let filtered = try await callTool(server, name: "list_furniture", arguments: ["name": .string("Armoire")])
        guard case .array(let furArr)? = filtered["furniture"] else {
            return XCTFail("Expected furniture array")
        }
        XCTAssertEqual(furArr.count, 1)
        XCTAssertEqual(furArr[0]["angle"]?.numberValue ?? -1, 90, accuracy: 1e-3)
    }

    func testMCPGetElementAndSetAttribute() async throws {
        let session = try makeSession()
        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))
        let snap = try await session.snapshot()
        let table = try XCTUnwrap(snap.pieces.first(where: { $0.name == "Table" }))

        let el = try await callTool(server, name: "get_element", arguments: ["id": .string(table.id)])
        XCTAssertEqual(el["name"], .string("pieceOfFurniture"))
        XCTAssertEqual(el["attributes"]?["name"], .string("Table"))

        let updated = try await callTool(server, name: "set_attribute", arguments: [
            "id": .string(table.id),
            "name": .string("description"),
            "value": .string("Chene massif")
        ])
        XCTAssertEqual(updated["attributes"]?["description"], .string("Chene massif"))

        let cleared = try await callTool(server, name: "set_attribute", arguments: [
            "id": .string(table.id),
            "name": .string("description"),
            "value": .null
        ])
        XCTAssertNil(cleared["attributes"]?["description"])
    }

    func testMCPMoveRotateResizeFurniture() async throws {
        let session = try makeSession()
        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))

        let moved = try await callTool(server, name: "move_furniture", arguments: [
            "name": .string("Table"),
            "dx": .number(15),
            "dy": .number(-5),
            "elevation": .number(12)
        ])
        XCTAssertEqual(moved["x"]?.numberValue ?? 0, 215, accuracy: 1e-3)
        XCTAssertEqual(moved["elevation"]?.numberValue ?? 0, 12, accuracy: 1e-3)

        let rotated = try await callTool(server, name: "rotate_furniture", arguments: [
            "name": .string("Table"),
            "angle": .number(45)
        ])
        XCTAssertEqual(rotated["angle"]?.numberValue ?? 0, 45, accuracy: 1e-3)

        let rotatedDelta = try await callTool(server, name: "rotate_furniture", arguments: [
            "name": .string("Table"),
            "dangle": .number(45)
        ])
        XCTAssertEqual(rotatedDelta["angle"]?.numberValue ?? 0, 90, accuracy: 1e-3)

        let resized = try await callTool(server, name: "resize_furniture", arguments: [
            "name": .string("Table"),
            "width": .number(180),
            "depth": .number(90)
        ])
        XCTAssertEqual(resized["width"]?.numberValue ?? 0, 180, accuracy: 1e-3)
        XCTAssertEqual(resized["depth"]?.numberValue ?? 0, 90, accuracy: 1e-3)
    }

    func testMCPMoveWallAndSetBaseboard() async throws {
        let session = try makeSession()
        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))
        let snap = try await session.snapshot()
        let wall = try XCTUnwrap(snap.walls.first)

        let movedWall = try await callTool(server, name: "move_wall", arguments: [
            "id": .string(wall.id),
            "end": .array([.number(wall.end.x + 20), .number(wall.end.y)])
        ])
        guard case .array(let endArr)? = movedWall["end"] else {
            return XCTFail("Expected end array")
        }
        XCTAssertEqual(endArr[0].numberValue ?? 0, wall.end.x + 20, accuracy: 1e-3)

        let withBB = try await callTool(server, name: "set_baseboard", arguments: [
            "wall_id": .string(wall.id),
            "side": .string("left"),
            "height": .number(10),
            "thickness": .number(1.5),
            "color": .string("#12AB34")
        ])
        XCTAssertEqual(withBB["leftBaseboard"]?["color"], .string("#12AB34"))

        let wallEl = await session.document.home.element(id: wall.id)
        let bbEl = wallEl?.elements(named: "baseboard").first(where: { $0.attribute("attribute") == "leftSideBaseboard" })
        XCTAssertEqual(bbEl?.attribute("color"), "FF12AB34")

        let removedBB = try await callTool(server, name: "set_baseboard", arguments: [
            "wall_id": .string(wall.id),
            "side": .string("left"),
            "remove": .bool(true)
        ])
        XCTAssertEqual(removedBB["leftBaseboard"], .null)
    }

    func testMCPRenameRoom() async throws {
        let session = try makeSession()
        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))
        let snap = try await session.snapshot()
        let room = try XCTUnwrap(snap.rooms.first)

        let renamed = try await callTool(server, name: "rename_room", arguments: [
            "id": .string(room.id),
            "name": .string("Cuisine")
        ])
        XCTAssertEqual(renamed["name"], .string("Cuisine"))

        let cleared = try await callTool(server, name: "rename_room", arguments: [
            "id": .string(room.id),
            "name": .null
        ])
        XCTAssertEqual(cleared["name"], .null)
    }

    func testMCPUndoRedoAndSave() async throws {
        let tmp = makeTempURL()
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.copyItem(at: fixtureURL("f2-furniture"), to: tmp)

        let session = try HomeSession.open(url: tmp)
        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))

        _ = try await callTool(server, name: "move_furniture", arguments: [
            "name": .string("Table"),
            "dx": .number(30)
        ])
        let undoRes = try await callTool(server, name: "undo")
        XCTAssertEqual(undoRes["undone"], .bool(true))
        XCTAssertEqual(undoRes["label"], .string("Deplacer Table"))

        let redoRes = try await callTool(server, name: "redo")
        XCTAssertEqual(redoRes["redone"], .bool(true))
        XCTAssertEqual(redoRes["label"], .string("Deplacer Table"))

        let saveRes = try await callTool(server, name: "save")
        XCTAssertEqual(saveRes["saved"], .string(tmp.path))

        let reopened = try HomeSession.open(url: tmp)
        let snap = try await reopened.snapshot()
        let table = try XCTUnwrap(snap.pieces.first(where: { $0.name == "Table" }))
        XCTAssertEqual(table.x, 230, accuracy: 1e-3)
    }

    func testMCPErrorCases() async throws {
        let session = try makeSession()
        // Duplicate "Table" name to test ambiguous name error
        try await session.apply("Duplicate Table") { doc in
            var dup = try XCTUnwrap(doc.root.elements(named: "pieceOfFurniture").first(where: { $0.attribute("name") == "Table" }))
            dup.setAttribute("id", "table-dup-id")
            doc.root.children.append(.element(dup))
        }

        let server = MCPServer(name: "roomcraft", version: "0.1.0", tools: SceneTools.tools(for: session))

        let unknownId = try await callTool(server, name: "get_element", arguments: ["id": .string("missing")], expectError: true)
        XCTAssertTrue(unknownId.stringValue?.contains("missing") ?? false)

        let unknownName = try await callTool(server, name: "move_furniture", arguments: [
            "name": .string("Inexistant"),
            "x": .number(10)
        ], expectError: true)
        XCTAssertTrue(unknownName.stringValue?.contains("Inexistant") ?? false)

        let ambiguous = try await callTool(server, name: "move_furniture", arguments: [
            "name": .string("Table"),
            "x": .number(10)
        ], expectError: true)
        XCTAssertTrue(ambiguous.stringValue?.contains("table-dup-id") ?? false)

        let noMove = try await callTool(server, name: "move_furniture", arguments: [
            "name": .string("Armoire")
        ], expectError: true)
        XCTAssertNotNil(noMove.stringValue)

        let badColor = try await callTool(server, name: "set_baseboard", arguments: [
            "wall_id": .string("nope"),
            "side": .string("invalid")
        ], expectError: true)
        XCTAssertNotNil(badColor.stringValue)
    }
}
