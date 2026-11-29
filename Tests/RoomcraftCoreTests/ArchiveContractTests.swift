import XCTest
@testable import RoomcraftCore

/// Contract for Sh3dArchive. Do not edit: implementation must make these pass.
final class ArchiveContractTests: XCTestCase {
    private func sample() -> Sh3dArchive {
        var big = Data()
        for i in 0..<200_000 { big.append(UInt8(i % 7)) }
        return Sh3dArchive(entries: [
            ArchiveEntry(path: "Home.xml", data: Data("<home name='Séjour'/>".utf8)),
            ArchiveEntry(path: "0", data: Data([0, 1, 2, 255])),
            ArchiveEntry(path: "1/", data: Data()),
            ArchiveEntry(path: "1/model.obj", data: Data("v 0 0 0\n".utf8)),
            ArchiveEntry(path: "empty", data: Data()),
            ArchiveEntry(path: "big.bin", data: big),
        ])
    }

    func testRoundTripKeepsPathsOrderAndBytes() throws {
        let a = sample()
        let b = try Sh3dArchive.read(data: try a.data())
        XCTAssertEqual(b.paths, a.paths)
        XCTAssertEqual(b, a)
    }

    func testDeflateShrinksCompressibleData() throws {
        XCTAssertLessThan(try sample().data().count, 100_000)
    }

    func testFileRoundTripAndExternalReadability() throws {
        let url = URL(fileURLWithPath: "/tmp/roomcraft-archive-contract.zip")
        try? FileManager.default.removeItem(at: url)
        try sample().write(to: url)
        XCTAssertEqual(try Sh3dArchive.read(from: url), sample())
        try sample().write(to: url) // overwrite existing file
        XCTAssertEqual(try Sh3dArchive.read(from: url).paths, sample().paths)
    }

    func testSubscriptReplaceAppendRemove() {
        var a = sample()
        a["0"] = Data([9])
        XCTAssertEqual(a.paths.first(where: { $0 == "0" }), "0")
        XCTAssertEqual(a.paths.firstIndex(of: "0"), 1)
        a["app-meta.json"] = Data("{}".utf8)
        XCTAssertEqual(a.paths.last, "app-meta.json")
        a["empty"] = nil
        XCTAssertFalse(a.paths.contains("empty"))
        XCTAssertEqual(a["0"], Data([9]))
    }

    func testNotAZipThrows() {
        XCTAssertThrowsError(try Sh3dArchive.read(data: Data("hello, not a zip".utf8))) { error in
            XCTAssertEqual(error as? ArchiveError, .notAZip)
        }
    }

    func testReadsZipMadeByPython() throws {
        // Fixture made with python zipfile: stored + deflated entries, nested dir, unicode name.
        let url = try XCTUnwrap(Bundle.module.url(forResource: "python-made", withExtension: "zip", subdirectory: "Fixtures/archive"))
        let a = try Sh3dArchive.read(from: url)
        XCTAssertEqual(a["stored.txt"], Data("stored entry\n".utf8))
        XCTAssertEqual(a["deflated.txt"], Data(String(repeating: "roomcraft ", count: 500).utf8))
        XCTAssertEqual(a["dir/nested/é.txt"], Data("unicode\n".utf8))
    }
}
