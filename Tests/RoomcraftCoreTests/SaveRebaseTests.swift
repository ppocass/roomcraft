import XCTest
@testable import RoomcraftCore

/// After a save the document is clean, and a second save writes the edited state (not the opened one).
final class SaveRebaseTests: XCTestCase {
    private func fixture() throws -> URL {
        try XCTUnwrap(Bundle.module.url(forResource: "f2-furniture", withExtension: "sh3d", subdirectory: "Fixtures/sh3d"))
    }

    func testSaveRebasesDocument() throws {
        var doc = try Sh3dDocument.open(url: fixture())
        let table = try XCTUnwrap(try doc.snapshot.pieces.first { $0.name == "Table" })
        try doc.home.movePiece(id: table.id, x: 321, y: 123)
        XCTAssertTrue(doc.isModified)
        let out = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rebase-\(UUID().uuidString).sh3d")
        try doc.saveAndRebase(to: out)
        XCTAssertFalse(doc.isModified)
        XCTAssertNil(doc.archive["Home"])
        let out2 = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("rebase2-\(UUID().uuidString).sh3d")
        try doc.save(to: out2)   // unmodified save after rebase must still contain the move
        let again = try Sh3dDocument.open(url: out2)
        let t2 = try XCTUnwrap(try again.snapshot.pieces.first { $0.name == "Table" })
        XCTAssertEqual(t2.x, 321, accuracy: 1e-3)
        XCTAssertNil(again.archive["Home"])
    }

    func testSessionSaveClearsModifiedAndKeepsUndo() async throws {
        let src = try fixture()
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("sess-\(UUID().uuidString).sh3d")
        try FileManager.default.copyItem(at: src, to: tmp)
        let session = try HomeSession.open(url: tmp)
        let id = try await session.snapshot().pieces.first { $0.name == "Table" }!.id
        try await session.apply("Deplacer") { try $0.movePiece(id: id, x: 300, y: 100) }
        try await session.save()
        let modified = await session.document.isModified
        XCTAssertFalse(modified)
        let canUndo = await session.canUndo
        XCTAssertTrue(canUndo)
        let noop = try await session.apply("Rien") { _ in }
        XCTAssertFalse(noop)
    }
}
