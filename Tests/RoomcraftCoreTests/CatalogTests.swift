import XCTest
@testable import RoomcraftCore

/// Furniture catalog (tools/catalog-build): index decoding, search, placement in a home.
/// Fixtures/catalog holds 5 pieces of the Sweet Home 3D base catalog (GPL / CC-BY): a bed, a sofa, a shelf unit,
/// a light and a window, with their packages.
final class CatalogTests: XCTestCase {
    private var fixtureDir: URL {
        Bundle.module.url(forResource: "Fixtures", withExtension: nil)!.appendingPathComponent("catalog")
    }

    private func loadIndex() throws -> CatalogIndex {
        try CatalogIndex.decode(Data(contentsOf: fixtureDir.appendingPathComponent("index.json")))
    }

    private func package(_ piece: CatalogPiece) throws -> CatalogPackage {
        let url = fixtureDir.appendingPathComponent("packages/\(piece.library)/\(piece.asset).zip")
        return try CatalogPackage.read(Data(contentsOf: url))
    }

    private func emptyDocument() throws -> Sh3dDocument {
        let xml = "<?xml version='1.0'?>\n<home version='7400' wallHeight='250.0'>\n</home>\n"
        let archive = Sh3dArchive(entries: [ArchiveEntry(path: "Home.xml", data: Data(xml.utf8))])
        return try Sh3dDocument.open(data: archive.data())
    }

    func testIndexDecodes() throws {
        let index = try loadIndex()
        XCTAssertEqual(index.pieces.count, 5)
        let kinds = Dictionary(uniqueKeysWithValues: index.pieces.map { ($0.id, $0.kind) })
        XCTAssertEqual(kinds["eTeks#window85x123"], .doorOrWindow)
        XCTAssertEqual(kinds["eTeks#lightSource"], .light)
        XCTAssertEqual(kinds["eTeks#bedsideTable"], .shelfUnit)
        XCTAssertEqual(index.pieces.first { $0.id == "eTeks#sofa" }?.name.fr, "Canapé")
    }

    func testSearchFrenchEnglishAndAccents() throws {
        let pieces = try loadIndex().pieces
        XCTAssertEqual(CatalogSearch.search(pieces, query: "canape").first?.id, "eTeks#sofa")
        XCTAssertEqual(CatalogSearch.search(pieces, query: "Canapé").first?.id, "eTeks#sofa")
        XCTAssertEqual(CatalogSearch.search(pieces, query: "sofa").first?.id, "eTeks#sofa")
        XCTAssertEqual(CatalogSearch.search(pieces, query: "fenetre").first?.id, "eTeks#window85x123")
        XCTAssertEqual(CatalogSearch.search(pieces, query: "window").first?.id, "eTeks#window85x123")
        XCTAssertEqual(CatalogSearch.search(pieces, query: "lit 140").first?.id, "eTeks#bed140x190")
        XCTAssertTrue(CatalogSearch.search(pieces, query: "zzzz").isEmpty)
        XCTAssertEqual(CatalogSearch.search(pieces, query: "  ").count, 5)
        XCTAssertEqual(CatalogSearch.normalize("Canapé-lit  d'angle"), "canape lit d angle")
    }

    func testPlacementMatchesTemplate() throws {
        let index = try loadIndex()
        var doc = try emptyDocument()
        for piece in index.pieces {
            let id = try doc.placeCatalogPiece(piece, package: package(piece), x: 120, y: 340, level: nil)
            let el = try XCTUnwrap(doc.home.element(id: id))
            let template = try XMLCodec.parse(Data(piece.template
                .replacingOccurrences(of: "{{ID}}", with: "x")
                .replacingOccurrences(of: "{{X}}", with: "120.0")
                .replacingOccurrences(of: "{{Y}}", with: "340.0").utf8)).root
            XCTAssertEqual(el.name, template.name)
            let skip: Set<String> = ["id", "model", "icon", "planIcon"]
            XCTAssertEqual(el.attributes.filter { !skip.contains($0.name) },
                           template.attributes.filter { !skip.contains($0.name) }, piece.id)
            XCTAssertEqual(el.children.count, template.children.count, piece.id)
            let model = try XCTUnwrap(el.attribute("model"))
            XCTAssertNotNil(doc.archive[model], "model entry \(model)")
            if let icon = el.attribute("icon") { XCTAssertNotNil(doc.archive[icon]) }
            XCTAssertTrue(id.hasPrefix(el.name + "-"))
        }
        let snap = try doc.snapshot
        XCTAssertEqual(snap.pieces.count, 5)
        XCTAssertEqual(snap.pieces.filter { $0.kind == .doorOrWindow }.count, 1)

        // Saved and reopened: same pieces, models still there.
        let reopened = try Sh3dDocument.open(data: doc.saveData())
        XCTAssertEqual(try reopened.snapshot.pieces.map(\.id), snap.pieces.map(\.id))
        for piece in try reopened.snapshot.pieces {
            XCTAssertNotNil(reopened.archive[piece.model ?? ""], piece.id)
        }
        XCTAssertEqual(doc.catalogIdsInHome, Set(index.pieces.map(\.id)))
    }

    func testSamePieceTwiceSharesItsModel() throws {
        let sofa = try XCTUnwrap(loadIndex().pieces.first { $0.id == "eTeks#sofa" })
        var doc = try emptyDocument()
        let first = try doc.placeCatalogPiece(sofa, package: package(sofa), x: 0, y: 0, level: nil)
        let entriesAfterFirst = doc.archive.entries.count
        let second = try doc.placeCatalogPiece(sofa, package: package(sofa), x: 200, y: 0, level: nil)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(doc.archive.entries.count, entriesAfterFirst)
        XCTAssertEqual(doc.home.element(id: first)?.attribute("model"), doc.home.element(id: second)?.attribute("model"))
    }

    func testAngleDepthAndLevel() throws {
        let window = try XCTUnwrap(loadIndex().pieces.first { $0.id == "eTeks#window85x123" })
        var doc = try emptyDocument()
        let id = try doc.placeCatalogPiece(window, package: package(window), x: 10, y: 20,
                                           angle: -Double.pi / 2, depth: 20, level: "level-1")
        let el = try XCTUnwrap(doc.home.element(id: id))
        XCTAssertEqual(el.attribute("level"), "level-1")
        XCTAssertEqual(el.attribute("depth"), "20.0")
        XCTAssertEqual(Double(el.attribute("angle") ?? "") ?? 0, 3 * Double.pi / 2, accuracy: 1e-5)
        XCTAssertEqual(el.elements(named: "sash").count, 1)
    }

    func testBadPackageIsRejected() throws {
        let archive = Sh3dArchive(entries: [ArchiveEntry(path: "icon.png", data: Data([1, 2, 3]))])
        XCTAssertThrowsError(try CatalogPackage.read(archive.data()))
    }
}
