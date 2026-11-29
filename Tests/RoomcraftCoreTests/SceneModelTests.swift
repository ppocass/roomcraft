import XCTest
@testable import RoomcraftCore

final class SceneModelTests: XCTestCase {
    func testWallLength() {
        let wall = Wall(start: Vec2(x: 0, z: 0), end: Vec2(x: 3, z: 4))
        XCTAssertEqual(wall.lengthMeters, 5.0, accuracy: 1e-9)
    }

    func testSceneCodableRoundTrip() throws {
        let doc = SceneDocument(
            name: "Sample",
            walls: [Wall(id: "w1", start: Vec2(x: 0, z: 0), end: Vec2(x: 2.5, z: 0), frontBaseboard: BaseboardSpec())]
        )
        let data = try JSONEncoder().encode(doc)
        let decoded = try JSONDecoder().decode(SceneDocument.self, from: data)
        XCTAssertEqual(doc, decoded)
    }
}
