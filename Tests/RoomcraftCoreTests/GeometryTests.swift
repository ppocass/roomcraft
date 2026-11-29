import XCTest
@testable import RoomcraftCore

final class GeometryTests: XCTestCase {
    private func loadWallsFromFixture(_ name: String) throws -> [WallGeometryInput] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d"))
        let archive = try Sh3dArchive.read(from: url)
        let xmlData = try XCTUnwrap(archive["Home.xml"])
        let doc = try XMLCodec.parse(xmlData)
        return doc.root.elements(named: "wall").compactMap { el in
            guard let id = el.attribute("id"),
                  let xStart = sh3dParseNumber(el.attribute("xStart")),
                  let yStart = sh3dParseNumber(el.attribute("yStart")),
                  let xEnd = sh3dParseNumber(el.attribute("xEnd")),
                  let yEnd = sh3dParseNumber(el.attribute("yEnd")),
                  let thickness = sh3dParseNumber(el.attribute("thickness")) else {
                return nil
            }
            return WallGeometryInput(
                id: id,
                start: PlanPoint(xStart, yStart),
                end: PlanPoint(xEnd, yEnd),
                thickness: thickness,
                arcExtent: sh3dParseNumber(el.attribute("arcExtent")),
                wallAtStart: el.attribute("wallAtStart"),
                wallAtEnd: el.attribute("wallAtEnd")
            )
        }
    }

    private func loadReferenceWallPoints(_ name: String) throws -> [String: [PlanPoint]] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "\(name).wall-points", withExtension: "json", subdirectory: "Fixtures/geometry"))
        let data = try Data(contentsOf: url)
        let raw = try JSONDecoder().decode([String: [[Double]]].self, from: data)
        return raw.mapValues { pts in
            pts.map { PlanPoint($0[0], $0[1]) }
        }
    }

    private func assertOutlinesMatchOracle(_ fixtureName: String, tolerance: Double = 0.01) throws {
        let walls = try loadWallsFromFixture(fixtureName)
        let actual = WallGeometry.outlines(walls)
        let expected = try loadReferenceWallPoints(fixtureName)

        XCTAssertEqual(Set(actual.keys), Set(expected.keys))
        for (id, expPts) in expected {
            let actPts = try XCTUnwrap(actual[id], "Missing wall \(id)")
            XCTAssertEqual(actPts.count, expPts.count, "Point count mismatch for \(id)")
            for (a, e) in zip(actPts, expPts) {
                XCTAssertEqual(a.x, e.x, accuracy: tolerance, "x mismatch for \(id)")
                XCTAssertEqual(a.y, e.y, accuracy: tolerance, "y mismatch for \(id)")
            }
        }
    }

    func testWallOutlinesF1MatchesOracle() throws {
        try assertOutlinesMatchOracle("f1-walls")
    }

    func testWallOutlinesF3MatchesOracle() throws {
        try assertOutlinesMatchOracle("f3-levels")
    }

    func testWallOutlinesF4MatchesOracle() throws {
        try assertOutlinesMatchOracle("f4-angles")
    }

    func testWallOutlinesParallelAndNegativeArcEdgeCases() {
        let w1 = WallGeometryInput(id: "w1", start: PlanPoint(0, 0), end: PlanPoint(200, 0), thickness: 10, wallAtEnd: "w2")
        let w2 = WallGeometryInput(id: "w2", start: PlanPoint(200, 0), end: PlanPoint(400, 0), thickness: 10, wallAtStart: "w1")
        let arcNeg = WallGeometryInput(id: "arc-neg", start: PlanPoint(0, 300), end: PlanPoint(300, 300), thickness: 12, arcExtent: -.pi / 2.0)

        let outlines = WallGeometry.outlines([w1, w2, arcNeg])
        XCTAssertEqual(outlines["w1"], [PlanPoint(0, -5), PlanPoint(200, -5), PlanPoint(200, 5), PlanPoint(0, 5)])
        XCTAssertEqual(outlines["w2"], [PlanPoint(200, -5), PlanPoint(400, -5), PlanPoint(400, 5), PlanPoint(200, 5)])
        let arcPts = outlines["arc-neg"] ?? []
        XCTAssertGreaterThan(arcPts.count, 8)
        XCTAssertEqual(arcPts.count % 2, 0)
        XCTAssertGreaterThan(Polygon2D.area(arcPts), 0)
    }

    func testPolygonAreaRectangleAndPentagon() {
        let rect = [PlanPoint(0, 0), PlanPoint(400, 0), PlanPoint(400, 300), PlanPoint(0, 300)]
        XCTAssertEqual(Polygon2D.signedArea(rect), 120_000, accuracy: 1e-6)
        XCTAssertEqual(Polygon2D.area(rect), 120_000, accuracy: 1e-6)
        XCTAssertEqual(Polygon2D.signedArea(rect.reversed()), -120_000, accuracy: 1e-6)

        let pentagon = [
            PlanPoint(0, 0),
            PlanPoint(500, 0),
            PlanPoint(650, 250),
            PlanPoint(300, 450),
            PlanPoint(-100, 250),
        ]
        XCTAssertEqual(Polygon2D.area(pentagon), 231_250, accuracy: 1e-6)
    }

    func testPolygonContains() {
        let lShape = [
            PlanPoint(0, 0),
            PlanPoint(300, 0),
            PlanPoint(300, 100),
            PlanPoint(100, 100),
            PlanPoint(100, 300),
            PlanPoint(0, 300),
        ]
        XCTAssertTrue(Polygon2D.contains(lShape, PlanPoint(50, 50)))
        XCTAssertTrue(Polygon2D.contains(lShape, PlanPoint(200, 50)))
        XCTAssertTrue(Polygon2D.contains(lShape, PlanPoint(50, 200)))
        XCTAssertFalse(Polygon2D.contains(lShape, PlanPoint(200, 200)))
        XCTAssertFalse(Polygon2D.contains(lShape, PlanPoint(-10, 50)))
        XCTAssertFalse(Polygon2D.contains(lShape, PlanPoint(50, 350)))
    }

    private func verifyTriangulation(_ polygon: [PlanPoint]) {
        let tris = Polygon2D.triangulate(polygon)
        XCTAssertEqual(tris.count % 3, 0)
        XCTAssertGreaterThan(tris.count, 0)

        let polySigned = Polygon2D.signedArea(polygon)
        let polySign = polySigned > 0 ? 1.0 : -1.0
        var sumAreas = 0.0

        for i in stride(from: 0, to: tris.count, by: 3) {
            let a = polygon[tris[i]]
            let b = polygon[tris[i + 1]]
            let c = polygon[tris[i + 2]]
            let triSigned = Polygon2D.signedArea([a, b, c])
            XCTAssertGreaterThan(triSigned * polySign, 0, "Triangle winding must match polygon")
            sumAreas += abs(triSigned)
        }
        XCTAssertEqual(sumAreas, abs(polySigned), accuracy: 1e-6)
    }

    func testTriangulateSquareBothWindings() {
        let square = [PlanPoint(0, 0), PlanPoint(100, 0), PlanPoint(100, 100), PlanPoint(0, 100)]
        XCTAssertEqual(Polygon2D.triangulate(square).count, 6)
        verifyTriangulation(square)
        verifyTriangulation(Array(square.reversed()))
    }

    func testTriangulateLShapeBothWindings() {
        let lShape = [
            PlanPoint(0, 0),
            PlanPoint(300, 0),
            PlanPoint(300, 100),
            PlanPoint(100, 100),
            PlanPoint(100, 300),
            PlanPoint(0, 300),
        ]
        XCTAssertEqual(Polygon2D.triangulate(lShape).count, 12)
        verifyTriangulation(lShape)
        verifyTriangulation(Array(lShape.reversed()))
    }

    func testTriangulateCollinearDuplicatesAndDegenerates() {
        let messy = [
            PlanPoint(0, 0),
            PlanPoint(0, 0),       // duplicate
            PlanPoint(150, 0),     // collinear
            PlanPoint(300, 0),
            PlanPoint(300, 100),
            PlanPoint(200, 100),   // collinear
            PlanPoint(100, 100),
            PlanPoint(100, 100),   // duplicate
            PlanPoint(100, 300),
            PlanPoint(0, 300),
            PlanPoint(0, 150),     // collinear
        ]
        verifyTriangulation(messy)
        verifyTriangulation(Array(messy.reversed()))

        XCTAssertEqual(Polygon2D.triangulate([PlanPoint(0, 0), PlanPoint(10, 0)]), [])
        XCTAssertEqual(Polygon2D.triangulate([PlanPoint(0, 0), PlanPoint(50, 0), PlanPoint(100, 0)]), [])
    }

    private struct PosKey: Hashable {
        let x: Int64
        let y: Int64
        let z: Int64
        init(_ v: Vec3) {
            self.x = Int64((v.x * 1_000_000).rounded())
            self.y = Int64((v.y * 1_000_000).rounded())
            self.z = Int64((v.z * 1_000_000).rounded())
        }
    }

    private struct EdgeKey: Hashable {
        let a: PosKey
        let b: PosKey
        init(_ p1: PosKey, _ p2: PosKey) {
            if (p1.x, p1.y, p1.z) <= (p2.x, p2.y, p2.z) {
                self.a = p1; self.b = p2
            } else {
                self.a = p2; self.b = p1
            }
        }
    }

    func testPrismTriangleCountAndWatertightEdges() {
        let rect = [PlanPoint(0, 0), PlanPoint(400, 0), PlanPoint(400, 300), PlanPoint(0, 300)]
        let rectPrism = MeshBuilder.prism(outline: rect, bottom: 0, top: 250)
        XCTAssertEqual(rectPrism.triangleCount, 12)
        XCTAssertEqual(rectPrism.positions.count, rectPrism.normals.count)

        let lShape = [
            PlanPoint(0, 0),
            PlanPoint(300, 0),
            PlanPoint(300, 100),
            PlanPoint(100, 100),
            PlanPoint(100, 300),
            PlanPoint(0, 300),
        ]
        let lPrism = MeshBuilder.prism(outline: lShape, bottom: 10, top: 260)
        XCTAssertEqual(lPrism.triangleCount, 20)

        for mesh in [rectPrism, lPrism] {
            var edgeCounts: [EdgeKey: Int] = [:]
            for t in 0..<mesh.triangleCount {
                let p0 = PosKey(mesh.positions[Int(mesh.indices[3 * t])])
                let p1 = PosKey(mesh.positions[Int(mesh.indices[3 * t + 1])])
                let p2 = PosKey(mesh.positions[Int(mesh.indices[3 * t + 2])])
                edgeCounts[EdgeKey(p0, p1), default: 0] += 1
                edgeCounts[EdgeKey(p1, p2), default: 0] += 1
                edgeCounts[EdgeKey(p2, p0), default: 0] += 1
            }
            XCTAssertFalse(edgeCounts.isEmpty)
            for (edge, count) in edgeCounts {
                XCTAssertEqual(count, 2, "Edge \(edge) shared by \(count) triangles instead of 2")
            }
        }
    }

    func testFloorNormalsAndWinding() {
        let rect = [PlanPoint(0, 0), PlanPoint(400, 0), PlanPoint(400, 300), PlanPoint(0, 300)]
        let up = MeshBuilder.floor(points: rect, elevation: 12, facingUp: true)
        XCTAssertEqual(up.triangleCount, 2)
        for n in up.normals {
            XCTAssertEqual(n, Vec3(x: 0, y: 1, z: 0))
        }
        for p in up.positions {
            XCTAssertEqual(p.y, 12)
        }
        let v0 = up.positions[Int(up.indices[0])]
        let v1 = up.positions[Int(up.indices[1])]
        let v2 = up.positions[Int(up.indices[2])]
        let crossY = (v1.z - v0.z) * (v2.x - v0.x) - (v1.x - v0.x) * (v2.z - v0.z)
        XCTAssertGreaterThan(crossY, 0)

        let down = MeshBuilder.floor(points: Array(rect.reversed()), elevation: 250, facingUp: false)
        XCTAssertEqual(down.triangleCount, 2)
        for n in down.normals {
            XCTAssertEqual(n, Vec3(x: 0, y: -1, z: 0))
        }
        let d0 = down.positions[Int(down.indices[0])]
        let d1 = down.positions[Int(down.indices[1])]
        let d2 = down.positions[Int(down.indices[2])]
        let downCrossY = (d1.z - d0.z) * (d2.x - d0.x) - (d1.x - d0.x) * (d2.z - d0.z)
        XCTAssertLessThan(downCrossY, 0)
    }

    func testBaseboardOutlineStraightAndCurved() {
        let straight = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let outline = WallGeometry.outlines([straight])["w"] ?? []
        XCTAssertEqual(outline.count, 4)

        let leftBaseboard = MeshBuilder.baseboardOutline(wallOutline: outline, side: .left, thickness: 2)
        XCTAssertEqual(leftBaseboard.count, 4)
        XCTAssertEqual(leftBaseboard[0].y, -5, accuracy: 1e-9)
        XCTAssertEqual(leftBaseboard[1].y, -5, accuracy: 1e-9)
        XCTAssertEqual(leftBaseboard[2].y, -7, accuracy: 1e-9)
        XCTAssertEqual(leftBaseboard[3].y, -7, accuracy: 1e-9)

        let rightBaseboard = MeshBuilder.baseboardOutline(wallOutline: outline, side: .right, thickness: 2)
        XCTAssertEqual(rightBaseboard.count, 4)
        XCTAssertEqual(rightBaseboard[0].y, 5, accuracy: 1e-9)
        XCTAssertEqual(rightBaseboard[1].y, 5, accuracy: 1e-9)
        XCTAssertEqual(rightBaseboard[2].y, 7, accuracy: 1e-9)
        XCTAssertEqual(rightBaseboard[3].y, 7, accuracy: 1e-9)

        let arc = WallGeometryInput(id: "a", start: PlanPoint(0, 0), end: PlanPoint(300, 0), thickness: 10, arcExtent: .pi / 2)
        let arcOutline = WallGeometry.outlines([arc])["a"] ?? []
        let arcBaseboard = MeshBuilder.baseboardOutline(wallOutline: arcOutline, side: .left, thickness: 1.5)
        XCTAssertEqual(arcBaseboard.count, arcOutline.count)
        XCTAssertGreaterThan(Polygon2D.area(arcBaseboard), 0)
    }

    func testTriMeshAppend() {
        let a = MeshBuilder.floor(points: [PlanPoint(0, 0), PlanPoint(10, 0), PlanPoint(10, 10), PlanPoint(0, 10)], elevation: 0)
        let b = MeshBuilder.floor(points: [PlanPoint(20, 0), PlanPoint(30, 0), PlanPoint(30, 10), PlanPoint(20, 10)], elevation: 5)
        var combined = a
        combined.append(b)
        XCTAssertEqual(combined.positions.count, a.positions.count + b.positions.count)
        XCTAssertEqual(combined.normals.count, a.normals.count + b.normals.count)
        XCTAssertEqual(combined.triangleCount, a.triangleCount + b.triangleCount)
        XCTAssertEqual(combined.indices.dropFirst(a.indices.count).min(), UInt32(a.positions.count))
    }

    func testTriMeshToObjRoundTrip() throws {
        let rect = [PlanPoint(0, 0), PlanPoint(100, 0), PlanPoint(100, 50), PlanPoint(0, 50)]
        let mesh = MeshBuilder.prism(outline: rect, bottom: 0, top: 200)
        let obj = mesh.toObj(groupName: "wall_box", material: "Plaster")
        let text = obj.serialize()
        let parsed = try ObjMesh.parse(text)

        XCTAssertEqual(parsed.positions.count, mesh.positions.count)
        XCTAssertEqual(parsed.normals.count, mesh.normals.count)
        XCTAssertEqual(parsed.groups.count, 1)
        XCTAssertEqual(parsed.groups[0].name, "wall_box")
        XCTAssertEqual(parsed.groups[0].material, "Plaster")
        XCTAssertEqual(parsed.groups[0].faces.count, mesh.triangleCount)
        XCTAssertNotNil(parsed.groups[0].faces[0].vertices[0].normal)
    }
}
