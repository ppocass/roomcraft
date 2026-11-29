import XCTest
@testable import RoomcraftCore

/// Contract for XMLCodec. Do not edit: implementation must make these pass.
final class XMLContractTests: XCTestCase {
    static let sample = """
    <?xml version='1.0'?>
    <!DOCTYPE home [
      <!ELEMENT home (wall*)>
      <!ATTLIST home name CDATA #IMPLIED>
    ]>
    <!-- made by test -->
    <home version='6500' name="Séjour &amp; cuisine" wallHeight='250'>
      <property name='a' value='x &lt; y &gt; z &quot;q&quot; &apos;s&apos; &#233;&#xE9;'/>
      <level id='level0' name='RDC' elevation='0' floorThickness='12' height='250'/>
      <wall id='wall0' level='level0' xStart='0' yStart='0' xEnd='400' yEnd='0' height='250' thickness='7.5'>
        <baseboard attribute='leftSideBaseboard' thickness='1' height='8' color='FFFFFFFF'/>
      </wall>
      <label text='Texte &lt;b&gt;'>a&amp;b</label>
      <![CDATA[raw <stuff> & co]]>
    </home>
    <!-- end -->

    """

    private func parseSample() throws -> XDocument {
        try XMLCodec.parse(Data(Self.sample.utf8))
    }

    func testDeclarationDoctypeProlog() throws {
        let d = try parseSample()
        XCTAssertEqual(d.declaration, "<?xml version='1.0'?>")
        XCTAssertTrue(d.doctype?.hasPrefix("<!DOCTYPE home [") ?? false)
        XCTAssertTrue(d.doctype?.hasSuffix("]>") ?? false)
        XCTAssertTrue(d.doctype?.contains("<!ATTLIST home name CDATA #IMPLIED>") ?? false)
        XCTAssertTrue(d.prolog.contains(.comment(" made by test ")))
        XCTAssertTrue(d.epilog.contains(.comment(" end ")))
        XCTAssertEqual(d.root.name, "home")
    }

    func testAttributesDecodedAndOrdered() throws {
        let d = try parseSample()
        XCTAssertEqual(d.root.attributes.map(\.name), ["version", "name", "wallHeight"])
        XCTAssertEqual(d.root.attribute("name"), "Séjour & cuisine")
        let prop = try XCTUnwrap(d.root.elements(named: "property").first)
        XCTAssertEqual(prop.attribute("value"), "x < y > z \"q\" 's' éé")
        let wall = try XCTUnwrap(d.root.elements(named: "wall").first)
        XCTAssertEqual(wall.attributes.map(\.name), ["id", "level", "xStart", "yStart", "xEnd", "yEnd", "height", "thickness"])
        XCTAssertEqual(wall.elements(named: "baseboard").first?.attribute("attribute"), "leftSideBaseboard")
    }

    func testTextCdataAndWhitespaceKept() throws {
        let d = try parseSample()
        let label = try XCTUnwrap(d.root.elements(named: "label").first)
        XCTAssertEqual(label.children, [.text("a&b")])
        XCTAssertTrue(d.root.children.contains(.cdata("raw <stuff> & co")))
        XCTAssertTrue(d.root.children.contains(where: { if case .text(let t) = $0 { return t.hasPrefix("\n") } else { return false } }))
        XCTAssertEqual(d.root.childElements.map(\.name), ["property", "level", "wall", "label"])
    }

    func testRoundTrip() throws {
        let d = try parseSample()
        let again = try XMLCodec.parse(XMLCodec.serialize(d))
        XCTAssertEqual(again, d)
    }

    func testEscapingOnWrite() throws {
        var root = XElement(name: "r")
        root.setAttribute("v", "a\"b<c&d>e\nf\tg")
        root.children = [.text("1 < 2 & 3 > 0")]
        let doc = XDocument(declaration: "<?xml version='1.0'?>", root: root)
        let out = String(decoding: XMLCodec.serialize(doc), as: UTF8.self)
        XCTAssertTrue(out.contains("&quot;"))
        XCTAssertTrue(out.contains("&#10;"))
        XCTAssertFalse(out.contains("a\"b"))
        XCTAssertEqual(try XMLCodec.parse(Data(out.utf8)), doc)
        let empty = XDocument(root: XElement(name: "e", attributes: [XAttribute("k", "v")]))
        XCTAssertTrue(String(decoding: XMLCodec.serialize(empty), as: UTF8.self).contains("<e k=\"v\"/>"))
    }

    func testMalformedThrows() {
        for bad in ["<a><b></a>", "<a>", "<a x='1></a>", "", "<a>&bogus;</a>", "<a></a><b/>"] {
            XCTAssertThrowsError(try XMLCodec.parse(Data(bad.utf8)), "should throw: \(bad)")
        }
    }

    func testLargeDocumentIsFast() throws {
        var s = "<?xml version='1.0'?>\n<home>\n"
        for i in 0..<20_000 {
            s += "  <wall id='w\(i)' xStart='\(i)' yStart='0' xEnd='\(i + 1)' yEnd='5' height='250' thickness='7.5'/>\n"
        }
        s += "</home>\n"
        let data = Data(s.utf8)
        let t0 = Date()
        let d = try XMLCodec.parse(data)
        _ = XMLCodec.serialize(d)
        XCTAssertEqual(d.root.childElements.count, 20_000)
        XCTAssertLessThan(Date().timeIntervalSince(t0), 3.0)
    }
}
