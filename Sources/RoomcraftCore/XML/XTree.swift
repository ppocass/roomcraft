import Foundation

// Lossless XML tree used for Home.xml. Prefix "X" avoids clashing with Foundation's XMLElement/XMLNode on macOS.

public struct XAttribute: Equatable, Hashable, Sendable {
    public var name: String
    public var value: String   // decoded (entities resolved)

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}

public indirect enum XNode: Equatable, Sendable {
    case element(XElement)
    case text(String)                    // decoded text, whitespace kept as-is
    case comment(String)                 // content between <!-- and -->
    case cdata(String)                   // content between <![CDATA[ and ]]>
    case processingInstruction(String)   // content between <? and ?>, e.g. "xml-stylesheet href='a'"
}

public struct XElement: Equatable, Sendable {
    public var name: String
    public var attributes: [XAttribute]  // source order preserved
    public var children: [XNode]

    public init(name: String, attributes: [XAttribute] = [], children: [XNode] = []) {
        self.name = name
        self.attributes = attributes
        self.children = children
    }

    public func attribute(_ name: String) -> String? {
        attributes.first(where: { $0.name == name })?.value
    }

    /// Existing attribute keeps its position; new one is appended; nil removes.
    public mutating func setAttribute(_ name: String, _ value: String?) {
        if let i = attributes.firstIndex(where: { $0.name == name }) {
            if let value { attributes[i].value = value } else { attributes.remove(at: i) }
        } else if let value {
            attributes.append(XAttribute(name, value))
        }
    }

    public var childElements: [XElement] {
        children.compactMap { if case .element(let e) = $0 { return e } else { return nil } }
    }

    public func elements(named name: String) -> [XElement] {
        childElements.filter { $0.name == name }
    }
}

public struct XDocument: Equatable, Sendable {
    public var declaration: String?   // raw, e.g. "<?xml version='1.0'?>"
    public var doctype: String?       // raw, e.g. "<!DOCTYPE home [ ... ]>" including internal subset
    public var prolog: [XNode]        // comments / PIs / whitespace between declaration and root (doctype excluded)
    public var root: XElement
    public var epilog: [XNode]        // after the root element

    public init(declaration: String? = nil, doctype: String? = nil, prolog: [XNode] = [], root: XElement, epilog: [XNode] = []) {
        self.declaration = declaration
        self.doctype = doctype
        self.prolog = prolog
        self.root = root
        self.epilog = epilog
    }
}

public enum XMLCodecError: Error, Equatable {
    case malformed(line: Int, message: String)
}

public enum XMLCodec {
    /// Hand-written UTF-8 parser (no XMLParser: it loses attribute order on Linux).
    /// Decodes &lt; &gt; &amp; &quot; &apos; &#NN; &#xHH; in text and attribute values.
    /// Throws XMLCodecError.malformed on mismatched/unclosed tags, bad entities, missing root.
    public static func parse(_ data: Data) throws -> XDocument {
        fatalError("TODO: XMLCodec.parse")
    }

    /// Writes declaration, then "\n" + doctype if present, prolog, root, epilog.
    /// Attributes in double quotes; escapes & < > " and \t \n \r (&#9; &#10; &#13;) in attribute values,
    /// & < > and \r in text. Element with no children is written self-closing: <name a="1"/>.
    /// Contract: parse(serialize(d)) == d.
    public static func serialize(_ document: XDocument) -> Data {
        fatalError("TODO: XMLCodec.serialize")
    }
}
