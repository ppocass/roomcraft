import XCTest
@testable import RoomcraftCore

final class Sh3dDocumentTests: XCTestCase {
    private func fixtureURL(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d") else {
            throw NSError(domain: "Sh3dDocumentTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name).sh3d"])
        }
        return url
    }

    private func hex(_ bytes: [UInt8]) -> String {
        bytes.map { b in
            let s = String(b, radix: 16, uppercase: false)
            return s.count == 1 ? "0" + s : s
        }.joined()
    }

    func testSHA1FIPSVectors() {
        XCTAssertEqual(hex(sha1(Data())), "da39a3ee5e6b4b0d3255bfef95601890afd80709")
        XCTAssertEqual(hex(sha1(Data("abc".utf8))), "a9993e364706816aba3e25717850c26c9cd0d89d")
        let millionA = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
        XCTAssertEqual(hex(sha1(millionA)), "34aa973cd4c4daa4f61eeb2bdbad27316534016f")
    }

    func testOpenWithoutHomeXMLThrows() throws {
        let archive = Sh3dArchive(entries: [ArchiveEntry(path: "Home", data: Data([1, 2, 3]))])
        let zipData = try archive.data()
        XCTAssertThrowsError(try Sh3dDocument.open(data: zipData)) { error in
            XCTAssertEqual(error as? HomeError, .noHomeXML)
        }
    }

    func testResaveWithoutModificationKeepsOriginalArchive() throws {
        let origData = try Data(contentsOf: fixtureURL("f2-furniture"))
        let origArchive = try Sh3dArchive.read(data: origData)

        let doc = try Sh3dDocument.open(data: origData)
        XCTAssertFalse(doc.isModified)

        let resavedData = try doc.saveData()
        let resavedArchive = try Sh3dArchive.read(data: resavedData)

        XCTAssertEqual(resavedArchive.entries, origArchive.entries)
        XCTAssertNotNil(resavedArchive["Home"])
    }

    func testSaveAfterModificationDropsHomeUpdatesXMLAndPreservesContentDigests() throws {
        let origData = try Data(contentsOf: fixtureURL("f2-furniture"))
        let origArchive = try Sh3dArchive.read(data: origData)

        var doc = try Sh3dDocument.open(data: origData)
        let table = try XCTUnwrap(doc.snapshot.pieces.first(where: { $0.name == "Table" }))
        try doc.home.movePiece(id: table.id, x: 250, y: 175)
        XCTAssertTrue(doc.isModified)

        let outURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("rc-test-\(UUID().uuidString).sh3d")
        defer { try? FileManager.default.removeItem(at: outURL) }

        try doc.save(to: outURL)
        let savedArchive = try Sh3dArchive.read(from: outURL)

        XCTAssertNil(savedArchive["Home"])
        XCTAssertEqual(savedArchive["ContentDigests"], origArchive["ContentDigests"])
        XCTAssertEqual(savedArchive["0/cube.obj"], origArchive["0/cube.obj"])
        XCTAssertEqual(savedArchive["0/cube.mtl"], origArchive["0/cube.mtl"])

        let savedHomeXML = try XCTUnwrap(savedArchive["Home.xml"])
        let reparsed = try XMLCodec.parse(savedHomeXML)
        XCTAssertEqual(reparsed, doc.home)

        let reopened = try Sh3dDocument.open(url: outURL)
        let movedTable = try XCTUnwrap(reopened.snapshot.pieces.first(where: { $0.id == table.id }))
        XCTAssertEqual(movedTable.x, 250, accuracy: 1e-4)
        XCTAssertEqual(movedTable.y, 175, accuracy: 1e-4)
    }

    func testAddContentBundleAssignsSmallestFreeIntegerAndRebuildsDigests() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f2-furniture"))
        let objBytes = Data("v 0 0 0\n".utf8)
        let mtlBytes = Data("newmtl m\n".utf8)
        let dir = doc.addContentBundle(["chair.obj": objBytes, "chair.mtl": mtlBytes])

        XCTAssertEqual(dir, "1")
        XCTAssertTrue(doc.isModified)

        // Reference 1/chair.obj once in Home.xml
        doc.home.root.children.append(.element(XElement(
            name: "pieceOfFurniture",
            attributes: [
                XAttribute("id", "p-chair"),
                XAttribute("name", "Chair"),
                XAttribute("model", "1/chair.obj"),
                XAttribute("x", "50.0"),
                XAttribute("y", "50.0"),
                XAttribute("width", "40.0"),
                XAttribute("depth", "40.0"),
                XAttribute("height", "80.0")
            ]
        )))

        let savedArchive = try Sh3dArchive.read(data: try doc.saveData())
        let digests = String(decoding: try XCTUnwrap(savedArchive["ContentDigests"]), as: UTF8.self)
        var expectedCombined = Data()
        expectedCombined.append(mtlBytes)
        expectedCombined.append(objBytes)
        let expectedDigest = Data(sha1(expectedCombined)).base64EncodedString()

        XCTAssertTrue(digests.contains("Name: 0/cube.obj\n"))
        XCTAssertTrue(digests.contains("Name: 1/chair.obj\nSHA-1-Digest: \(expectedDigest)\n"))

        // If two attributes reference different files inside "1/", unit name falls back to "1/"
        doc.home.root.children.append(.element(XElement(
            name: "pieceOfFurniture",
            attributes: [
                XAttribute("id", "p-chair-2"),
                XAttribute("name", "Chair2"),
                XAttribute("model", "1/chair.obj"),
                XAttribute("icon", "1/chair.mtl"),
                XAttribute("x", "60.0"),
                XAttribute("y", "60.0"),
                XAttribute("width", "40.0"),
                XAttribute("depth", "40.0"),
                XAttribute("height", "80.0")
            ]
        )))
        let savedMulti = try Sh3dArchive.read(data: try doc.saveData())
        let multiDigests = String(decoding: try XCTUnwrap(savedMulti["ContentDigests"]), as: UTF8.self)
        XCTAssertTrue(multiDigests.contains("Name: 1/\nSHA-1-Digest: \(expectedDigest)\n"))
    }

    func testAppMetaWriteAndRemove() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        XCTAssertNil(doc.appMeta)

        let meta = Data("{\"tag\":\"living\"}".utf8)
        doc.appMeta = meta
        XCTAssertTrue(doc.isModified)

        let withMetaData = try doc.saveData()
        var reopened = try Sh3dDocument.open(data: withMetaData)
        XCTAssertEqual(reopened.appMeta, meta)

        reopened.appMeta = nil
        XCTAssertTrue(reopened.isModified)
        let withoutMetaArchive = try Sh3dArchive.read(data: try reopened.saveData())
        XCTAssertNil(withoutMetaArchive[Sh3dDocument.appMetaEntry])
    }

    func testUndoHistoryPushUndoRedoLimitEqualityAndLabels() {
        var history = UndoHistory(0, limit: 2)
        XCTAssertEqual(history.current, 0)
        XCTAssertFalse(history.canUndo)
        XCTAssertFalse(history.canRedo)
        XCTAssertNil(history.undoLabel)
        XCTAssertNil(history.redoLabel)

        // Equal state ignored
        history.push(0, label: "noop")
        XCTAssertFalse(history.canUndo)

        history.push(1, label: "step1")
        XCTAssertTrue(history.canUndo)
        XCTAssertEqual(history.undoLabel, "step1")
        XCTAssertFalse(history.canRedo)

        history.push(2, label: "step2")
        history.push(3, label: "step3") // exceeds limit 2 -> drops step1
        XCTAssertEqual(history.current, 3)
        XCTAssertEqual(history.undoLabel, "step3")

        XCTAssertTrue(history.undo())
        XCTAssertEqual(history.current, 2)
        XCTAssertEqual(history.undoLabel, "step2")
        XCTAssertEqual(history.redoLabel, "step3")

        XCTAssertTrue(history.undo())
        XCTAssertEqual(history.current, 1)
        XCTAssertFalse(history.canUndo) // step1 was dropped
        XCTAssertFalse(history.undo())
        XCTAssertEqual(history.redoLabel, "step2")

        XCTAssertTrue(history.redo())
        XCTAssertEqual(history.current, 2)
        XCTAssertEqual(history.redoLabel, "step3")

        // New push clears redo
        history.push(4, label: "step4")
        XCTAssertFalse(history.canRedo)
        XCTAssertNil(history.redoLabel)
        XCTAssertEqual(history.undoLabel, "step4")
    }
}
