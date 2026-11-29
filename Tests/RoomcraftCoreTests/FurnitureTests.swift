import XCTest
@testable import RoomcraftCore

final class FurnitureTests: XCTestCase {
    private func fixtureURL(_ name: String) throws -> URL {
        guard let url = Bundle.module.url(forResource: name, withExtension: "sh3d", subdirectory: "Fixtures/sh3d") else {
            throw NSError(domain: "FurnitureTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Missing fixture \(name).sh3d"])
        }
        return url
    }

    private let wood = PartMaterial(color: "#C8A27A")
    private let white = PartMaterial(color: "#F2F0EB")
    private let dark = PartMaterial(color: "#3A3A3A")

    func testBoundsSingleBoxAndMultiPart() throws {
        let recipe = FurnitureRecipe(name: "Box", parts: [
            FurniturePart(id: "a", name: "A", role: "body", shape: .box(width: 10, height: 20, depth: 30),
                          position: Vec3(x: 5, y: 2, z: -3), material: wood),
            FurniturePart(id: "b", name: "B", role: "body", shape: .box(width: 4, height: 5, depth: 6),
                          position: Vec3(x: 20, y: 0, z: 10), material: wood)
        ])
        let b = try recipe.bounds()
        XCTAssertEqual(b.min.x, 5, accuracy: 1e-6)
        XCTAssertEqual(b.min.y, 0, accuracy: 1e-6)
        XCTAssertEqual(b.min.z, -3, accuracy: 1e-6)
        XCTAssertEqual(b.max.x, 24, accuracy: 1e-6)
        XCTAssertEqual(b.max.y, 22, accuracy: 1e-6)
        XCTAssertEqual(b.max.z, 27, accuracy: 1e-6)
    }

    func testBoundsRotatedBox90() throws {
        let recipe = FurnitureRecipe(name: "Rot", parts: [
            FurniturePart(id: "a", name: "A", role: "body", shape: .box(width: 20, height: 10, depth: 4),
                          position: Vec3(x: 0, y: 0, z: 0), rotationY: 90, material: wood)
        ])
        let b = try recipe.bounds()
        XCTAssertEqual(b.max.x - b.min.x, 4, accuracy: 1e-6)
        XCTAssertEqual(b.max.y - b.min.y, 10, accuracy: 1e-6)
        XCTAssertEqual(b.max.z - b.min.z, 20, accuracy: 1e-6)
    }

    func testBakeBoxParsedByObjAndMtl() throws {
        let recipe = FurnitureRecipe(name: "TwoBoxes", parts: [
            FurniturePart(id: "left", name: "Left", role: "body", shape: .box(width: 10, height: 20, depth: 30),
                          position: Vec3(x: 10, y: 5, z: 2), material: PartMaterial(color: "#FF8000")),
            FurniturePart(id: "right", name: "Right", role: "facade", shape: .box(width: 5, height: 10, depth: 5),
                          position: Vec3(x: 25, y: 5, z: 2), material: white)
        ])

        let baked = try recipe.bake(mtlFileName: "model.mtl")
        let mesh = try ObjMesh.parse(baked.obj)
        let mtls = try MtlLibrary.parse(baked.mtl)

        XCTAssertEqual(mesh.materialLibraries, ["model.mtl"])
        XCTAssertEqual(mesh.groups.map(\.name), ["left", "right"])
        XCTAssertEqual(mesh.groups.map(\.material), ["m_left", "m_right"])
        for group in mesh.groups {
            XCTAssertEqual(group.faces.count, 12)
            for face in group.faces {
                XCTAssertEqual(face.vertices.count, 3)
            }
        }
        for n in mesh.normals {
            let len = sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            XCTAssertEqual(len, 1.0, accuracy: 1e-5)
        }

        let bbox = try XCTUnwrap(mesh.boundingBox())
        XCTAssertEqual(bbox.min.x, 0, accuracy: 1e-5)
        XCTAssertEqual(bbox.min.y, 0, accuracy: 1e-5)
        XCTAssertEqual(bbox.min.z, 0, accuracy: 1e-5)
        XCTAssertEqual(bbox.max.x, 20, accuracy: 1e-5)
        XCTAssertEqual(bbox.max.y, 20, accuracy: 1e-5)
        XCTAssertEqual(bbox.max.z, 30, accuracy: 1e-5)

        XCTAssertEqual(mtls.count, 2)
        XCTAssertEqual(mtls[0].name, "m_left")
        XCTAssertEqual(mtls[0].shininess ?? 0, 20, accuracy: 1e-5)
        XCTAssertEqual(mtls[0].opacity ?? 0, 1, accuracy: 1e-5)
        XCTAssertEqual(mtls[0].diffuse?.x ?? -1, 1.0, accuracy: 1e-4)
        XCTAssertEqual(mtls[0].diffuse?.y ?? -1, 128.0 / 255.0, accuracy: 1e-4)
        XCTAssertEqual(mtls[0].diffuse?.z ?? -1, 0.0, accuracy: 1e-4)
    }

    func testBakeCylinderGeometryAndNormals() throws {
        let segments = 12
        let recipe = FurnitureRecipe(name: "Cyl", parts: [
            FurniturePart(id: "post", name: "Post", role: "leg",
                          shape: .cylinder(radius: 5, height: 30, segments: segments),
                          position: Vec3(x: 10, y: 5, z: 10), material: dark)
        ])
        let baked = try recipe.bake(mtlFileName: "model.mtl")
        let mesh = try ObjMesh.parse(baked.obj)
        XCTAssertEqual(mesh.groups.count, 1)
        XCTAssertEqual(mesh.groups[0].name, "post")
        XCTAssertEqual(mesh.groups[0].faces.count, segments * 4)

        for n in mesh.normals {
            let len = sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            XCTAssertEqual(len, 1.0, accuracy: 1e-5)
        }
        let bbox = try XCTUnwrap(mesh.boundingBox())
        XCTAssertEqual(bbox.min.x, 0, accuracy: 1e-5)
        XCTAssertEqual(bbox.min.y, 0, accuracy: 1e-5)
        XCTAssertEqual(bbox.min.z, 0, accuracy: 1e-5)
        XCTAssertEqual(bbox.max.x, 10, accuracy: 1e-5)
        XCTAssertEqual(bbox.max.y, 30, accuracy: 1e-5)
        XCTAssertEqual(bbox.max.z, 10, accuracy: 1e-5)
    }

    func testValidationErrors() {
        let empty = FurnitureRecipe(name: "Empty", parts: [])
        XCTAssertThrowsError(try empty.bounds()) { err in
            XCTAssertEqual(err as? FurnitureError, .empty)
        }

        let badBox = FurnitureRecipe(name: "Bad", parts: [
            FurniturePart(id: "p1", name: "P1", role: "body", shape: .box(width: 0, height: 10, depth: 10),
                          position: Vec3(x: 0, y: 0, z: 0), material: wood)
        ])
        XCTAssertThrowsError(try badBox.bounds()) { err in
            XCTAssertEqual(err as? FurnitureError, .badDimension(partId: "p1"))
        }

        let badCyl = FurnitureRecipe(name: "BadCyl", parts: [
            FurniturePart(id: "c1", name: "C1", role: "leg", shape: .cylinder(radius: 2, height: 10, segments: 2),
                          position: Vec3(x: 0, y: 0, z: 0), material: wood)
        ])
        XCTAssertThrowsError(try badCyl.bounds()) { err in
            XCTAssertEqual(err as? FurnitureError, .badDimension(partId: "c1"))
        }

        let dup = FurnitureRecipe(name: "Dup", parts: [
            FurniturePart(id: "x", name: "X1", role: "body", shape: .box(width: 1, height: 1, depth: 1),
                          position: Vec3(x: 0, y: 0, z: 0), material: wood),
            FurniturePart(id: "x", name: "X2", role: "body", shape: .box(width: 1, height: 1, depth: 1),
                          position: Vec3(x: 2, y: 0, z: 0), material: wood)
        ])
        XCTAssertThrowsError(try dup.bounds()) { err in
            XCTAssertEqual(err as? FurnitureError, .duplicatePartId("x"))
        }

        let badColor = FurnitureRecipe(name: "BadColor", parts: [
            FurniturePart(id: "c", name: "C", role: "body", shape: .box(width: 1, height: 1, depth: 1),
                          position: Vec3(x: 0, y: 0, z: 0), material: PartMaterial(color: "GGGGGG"))
        ])
        XCTAssertThrowsError(try badColor.bake(mtlFileName: "m.mtl")) { err in
            XCTAssertEqual(err as? FurnitureError, .badColor(partId: "c"))
        }
    }

    func testCabinetTemplatePartsAndDimensions() throws {
        let cab = try FurnitureTemplates.cabinet(
            name: "Armoire", width: 80, height: 200, depth: 40,
            shelves: 2, doors: 2, body: wood, facade: white, handle: dark
        )
        let ids = Set(cab.parts.map(\.id))
        XCTAssertEqual(ids, [
            "left-side", "right-side", "bottom", "top", "back",
            "shelf-1", "shelf-2", "door-1", "door-2", "handle-1", "handle-2"
        ])
        let b = try cab.bounds()
        XCTAssertEqual(b.min.x, 0, accuracy: 1e-6)
        XCTAssertEqual(b.min.y, 0, accuracy: 1e-6)
        XCTAssertEqual(b.min.z, 0, accuracy: 1e-6)
        XCTAssertEqual(b.max.x, 80, accuracy: 1e-6)
        XCTAssertEqual(b.max.y, 200, accuracy: 1e-6)
        XCTAssertEqual(b.max.z, 42, accuracy: 1e-6)

        let openCab = try FurnitureTemplates.cabinet(
            name: "Open", width: 80, height: 180, depth: 35,
            shelves: 3, doors: 0, body: wood, facade: white, handle: dark
        )
        XCTAssertEqual(openCab.parts.count, 8)
        let openBounds = try openCab.bounds()
        XCTAssertEqual(openBounds.max.z, 35, accuracy: 1e-6)
    }

    func testTableTemplatePartsAndDimensions() throws {
        let tab = try FurnitureTemplates.table(
            name: "Table", width: 140, height: 75, depth: 80,
            top: wood, legs: dark
        )
        XCTAssertEqual(tab.parts.count, 5)
        let b = try tab.bounds()
        XCTAssertEqual(b.max.x - b.min.x, 140, accuracy: 1e-6)
        XCTAssertEqual(b.max.y - b.min.y, 75, accuracy: 1e-6)
        XCTAssertEqual(b.max.z - b.min.z, 80, accuracy: 1e-6)
    }

    func testPlaceOnF1CreatesBundleAndAppMeta() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        let cab = try FurnitureTemplates.cabinet(
            name: "Armoire", width: 80, height: 200, depth: 40,
            body: wood, facade: white, handle: dark
        )
        let id = try FurnitureBaking.place(cab, in: &doc, x: 200, y: 150, angleDegrees: 90, elevation: 5)
        XCTAssertTrue(id.hasPrefix("pieceOfFurniture-"))
        let uuidPart = String(id.dropFirst("pieceOfFurniture-".count))
        XCTAssertEqual(uuidPart, uuidPart.lowercased())

        let snap = try doc.snapshot
        let piece = try XCTUnwrap(snap.pieces.first(where: { $0.id == id }))
        XCTAssertEqual(piece.x, 200, accuracy: 1e-3)
        XCTAssertEqual(piece.y, 150, accuracy: 1e-3)
        XCTAssertEqual(piece.elevation, 5, accuracy: 1e-3)
        XCTAssertEqual(piece.angle, .pi / 2, accuracy: 1e-5)
        XCTAssertEqual(piece.width, 80, accuracy: 1e-3)
        XCTAssertEqual(piece.height, 200, accuracy: 1e-3)
        XCTAssertEqual(piece.depth, 42, accuracy: 1e-3)
        XCTAssertEqual(piece.model, "0/model.obj")

        XCTAssertNotNil(doc.archive["0/model.obj"])
        XCTAssertNotNil(doc.archive["0/model.mtl"])

        let metaData = try XCTUnwrap(doc.appMeta)
        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: metaData) as? [String: Any])
        XCTAssertEqual(meta["formatVersion"] as? Int, 1)
        let pieces = try XCTUnwrap(meta["pieces"] as? [String: Any])
        let entry = try XCTUnwrap(pieces[id] as? [String: Any])
        XCTAssertEqual(entry["bundle"] as? String, "0")
        XCTAssertEqual((entry["bakedDigest"] as? String)?.count, 40)
    }

    func testPlacePreservesUnknownAppMetaKeys() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        doc.appMeta = Data(#"{"formatVersion":1,"customFlag":"keep-me","pieces":{"other":{"foo":42}}}"#.utf8)

        let tab = try FurnitureTemplates.table(name: "T", width: 120, height: 75, depth: 70, top: wood, legs: dark)
        let id = try FurnitureBaking.place(tab, in: &doc, x: 50, y: 60)

        let meta = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(doc.appMeta)) as? [String: Any])
        XCTAssertEqual(meta["customFlag"] as? String, "keep-me")
        let pieces = try XCTUnwrap(meta["pieces"] as? [String: Any])
        let other = try XCTUnwrap(pieces["other"] as? [String: Any])
        XCTAssertEqual(other["foo"] as? Int, 42)
        XCTAssertNotNil(pieces[id])
    }

    func testUpdateReplacesBundleAndKeepsPosition() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        let tab1 = try FurnitureTemplates.table(name: "T1", width: 120, height: 75, depth: 70, top: wood, legs: dark)
        let id = try FurnitureBaking.place(tab1, in: &doc, x: 111, y: 222, angleDegrees: 45, elevation: 3)

        let tab2 = try FurnitureTemplates.table(name: "T2", width: 180, height: 80, depth: 90, top: white, legs: dark)
        try FurnitureBaking.update(pieceId: id, recipe: tab2, in: &doc)

        XCTAssertNil(doc.archive["0/model.obj"])
        XCTAssertNil(doc.archive["0/model.mtl"])
        XCTAssertNotNil(doc.archive["1/model.obj"])
        XCTAssertNotNil(doc.archive["1/model.mtl"])

        let snap = try doc.snapshot
        let piece = try XCTUnwrap(snap.pieces.first(where: { $0.id == id }))
        XCTAssertEqual(piece.x, 111, accuracy: 1e-3)
        XCTAssertEqual(piece.y, 222, accuracy: 1e-3)
        XCTAssertEqual(piece.elevation, 3, accuracy: 1e-3)
        XCTAssertEqual(piece.angle, 45 * .pi / 180, accuracy: 1e-5)
        XCTAssertEqual(piece.width, 180, accuracy: 1e-3)
        XCTAssertEqual(piece.height, 80, accuracy: 1e-3)
        XCTAssertEqual(piece.depth, 90, accuracy: 1e-3)
        XCTAssertEqual(piece.model, "1/model.obj")

        let stored = try FurnitureBaking.recipe(pieceId: id, in: doc)
        XCTAssertEqual(stored, tab2)
    }

    func testUpdateNonRoomcraftPieceThrows() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f2-furniture"))
        let tab = try FurnitureTemplates.table(name: "T", width: 100, height: 75, depth: 60, top: wood, legs: dark)
        XCTAssertThrowsError(try FurnitureBaking.update(pieceId: "nonexistent", recipe: tab, in: &doc)) { err in
            XCTAssertEqual(err as? FurnitureError, .notARoomcraftPiece("nonexistent"))
        }
    }

    func testRecipeLookup() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        XCTAssertNil(try FurnitureBaking.recipe(pieceId: "missing", in: doc))

        let cab = try FurnitureTemplates.cabinet(name: "Cab", width: 60, height: 100, depth: 35, body: wood, facade: white, handle: dark)
        let id = try FurnitureBaking.place(cab, in: &doc, x: 10, y: 20)
        XCTAssertEqual(try FurnitureBaking.recipe(pieceId: id, in: doc), cab)
        XCTAssertNil(try FurnitureBaking.recipe(pieceId: "other", in: doc))
    }

    func testSaveAndReopenRoundTrip() throws {
        var doc = try Sh3dDocument.open(url: fixtureURL("f1-walls"))
        let cab = try FurnitureTemplates.cabinet(name: "Cab", width: 80, height: 200, depth: 40, body: wood, facade: white, handle: dark)
        let id = try FurnitureBaking.place(cab, in: &doc, x: 200, y: 150, angleDegrees: 90)

        let saved = try doc.saveData()
        let reopened = try Sh3dDocument.open(data: saved)
        XCTAssertNil(reopened.archive["Home"])
        XCTAssertNotNil(reopened.archive["ContentDigests"])
        XCTAssertEqual(try FurnitureBaking.recipe(pieceId: id, in: reopened), cab)

        let snap = try reopened.snapshot
        XCTAssertEqual(snap.pieces.count, 1)
        XCTAssertEqual(snap.pieces[0].id, id)
    }
}
