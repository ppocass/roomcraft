import XCTest
@testable import RoomcraftCore

/// Contract for ObjMesh / MtlLibrary. Do not edit: implementation must make these pass.
final class ObjContractTests: XCTestCase {
    static let obj = """
    # comment\r
    mtllib box.mtl
    v 0 0 0
    v 1 0 0
    v 1 1 0 1.0
    v 0 1 0
    vt 0 0
    vt 1 0
    vt 1 1 0
    vn 0 0 1
    s 1
    f 1 2 3
    g body
    usemtl wood
    f 1/1/1 2/2/1 3/3/1 4/1/1
    usemtl paint
    f -4//-1 -3//-1 \\
      -2//-1
    o handle
    f 1/1 2/2 4/3

    """

    func testParse() throws {
        let m = try ObjMesh.parse(Self.obj)
        XCTAssertEqual(m.materialLibraries, ["box.mtl"])
        XCTAssertEqual(m.positions.count, 4)
        XCTAssertEqual(m.positions[2], Vec3(x: 1, y: 1, z: 0))
        XCTAssertEqual(m.texcoords, [UV(u: 0, v: 0), UV(u: 1, v: 0), UV(u: 1, v: 1)])
        XCTAssertEqual(m.normals, [Vec3(x: 0, y: 0, z: 1)])
        XCTAssertEqual(m.groups.map(\.name), ["default", "body", "body", "handle"])
        XCTAssertEqual(m.groups.map(\.material), [nil, "wood", "paint", "paint"])
        XCTAssertEqual(m.groups[0].faces[0].vertices.map(\.position), [0, 1, 2])
        XCTAssertEqual(m.groups[1].faces[0].vertices[3], ObjVertexRef(position: 3, texcoord: 0, normal: 0))
        XCTAssertEqual(m.groups[2].faces[0].vertices, [
            ObjVertexRef(position: 0, normal: 0), ObjVertexRef(position: 1, normal: 0), ObjVertexRef(position: 2, normal: 0),
        ])
        XCTAssertEqual(m.groups[3].faces[0].vertices[2], ObjVertexRef(position: 3, texcoord: 2))
    }

    func testRoundTrip() throws {
        let m = try ObjMesh.parse(Self.obj)
        XCTAssertEqual(try ObjMesh.parse(m.serialize()), m)
    }

    func testNumberFormatting() throws {
        let m = ObjMesh(positions: [Vec3(x: 1, y: 0.5, z: -1.0 / 3.0)], groups: [])
        XCTAssertTrue(m.serialize().contains("v 1 0.5 -0.333333"))
    }

    func testBoundingBoxAndTriangulation() throws {
        let m = try ObjMesh.parse(Self.obj)
        let bb = try XCTUnwrap(m.boundingBox())
        XCTAssertEqual(bb.min, Vec3(x: 0, y: 0, z: 0))
        XCTAssertEqual(bb.max, Vec3(x: 1, y: 1, z: 0))
        XCTAssertNil(ObjMesh().boundingBox())
        let t = m.triangulated()
        XCTAssertTrue(t.groups.allSatisfy { $0.faces.allSatisfy { $0.vertices.count == 3 } })
        XCTAssertEqual(t.groups[1].faces.count, 2)
        XCTAssertEqual(t.groups[1].faces[1].vertices.map(\.position), [0, 2, 3])
    }

    func testMalformedThrows() {
        XCTAssertThrowsError(try ObjMesh.parse("v 0 0 0\nf 1 2 9\n"))
        XCTAssertThrowsError(try ObjMesh.parse("v 0 0 x\n"))
        XCTAssertThrowsError(try ObjMesh.parse("v 0 0 0\nv 1 0 0\nf 1 2\n"))
    }

    static let mtl = """
    newmtl wood
    Ka 0.1 0.1 0.1
    Kd 0.6 0.4 0.2
    Ks 0 0 0
    Ns 10
    d 1
    illum 2
    map_Kd -s 1 1 1 textures/oak.jpg
    Ke 0 0 0

    newmtl glass
    Kd 0.9 0.9 1
    Tr 0.75
    """

    func testMtl() throws {
        let mats = try MtlLibrary.parse(Self.mtl)
        XCTAssertEqual(mats.map(\.name), ["wood", "glass"])
        XCTAssertEqual(mats[0].diffuse, Vec3(x: 0.6, y: 0.4, z: 0.2))
        XCTAssertEqual(mats[0].shininess, 10)
        XCTAssertEqual(mats[0].illum, 2)
        XCTAssertEqual(mats[0].diffuseMap, "textures/oak.jpg")
        XCTAssertEqual(mats[0].extraLines, ["Ke 0 0 0"])
        XCTAssertEqual(mats[1].opacity ?? 0, 0.25, accuracy: 1e-9)
        XCTAssertEqual(try MtlLibrary.parse(MtlLibrary.serialize(mats)), mats)
    }
}
