import XCTest
@testable import RoomcraftCore

/// SH3D 7.x <shelfUnit> must be read as a piece (found missing on a real plan, 29/11/2026).
final class ShelfUnitTests: XCTestCase {
    func testShelfUnitIsAPiece() throws {
        let xml = """
        <home version="7400" wallHeight="250.0">
          <furnitureGroup id="g1" name="G" x="0.0" y="0.0" width="10.0" depth="10.0" height="10.0">
            <shelfUnit id="s1" name="Bibliotheque" model="1/a.obj" x="10.0" y="20.0" width="80.0" depth="30.0" height="200.0">
              <shelf elevation="40.0"/>
            </shelfUnit>
          </furnitureGroup>
          <shelfUnit id="s2" name="Dressoir" x="1.0" y="2.0" width="3.0" depth="4.0" height="5.0"/>
        </home>
        """
        let snap = try HomeSnapshot(xml: XMLCodec.parse(Data(xml.utf8)))
        XCTAssertEqual(snap.pieces.map(\.id), ["s1", "s2"])
        XCTAssertEqual(snap.pieces.map(\.kind), [.shelfUnit, .shelfUnit])
        XCTAssertEqual(snap.pieces[0].groupPath, ["g1"])
        var doc = try XMLCodec.parse(Data(xml.utf8))
        try doc.movePiece(id: "s1", x: 50, y: 60)
        XCTAssertEqual(doc.element(id: "s1")?.attribute("x"), "50.0")
        XCTAssertEqual(doc.element(id: "s1")?.elements(named: "shelf").count, 1)
    }
}
