import Foundation

enum XMLSerialize {
    static func serialize(_ document: XDocument) -> Data {
        var out: [UInt8] = []
        out.reserveCapacity(4096)

        if let decl = document.declaration {
            out.append(contentsOf: decl.utf8)
        }
        if let doctype = document.doctype {
            out.append(0x0A)
            out.append(contentsOf: doctype.utf8)
        }
        for node in document.prolog {
            appendNode(node, to: &out)
        }
        appendElement(document.root, to: &out)
        for node in document.epilog {
            appendNode(node, to: &out)
        }

        return Data(out)
    }

    private static func appendNode(_ node: XNode, to out: inout [UInt8]) {
        switch node {
        case .element(let el):
            appendElement(el, to: &out)
        case .text(let s):
            appendEscapedText(s, to: &out)
        case .comment(let s):
            out.append(contentsOf: "<!--".utf8)
            out.append(contentsOf: s.utf8)
            out.append(contentsOf: "-->".utf8)
        case .cdata(let s):
            out.append(contentsOf: "<![CDATA[".utf8)
            out.append(contentsOf: s.utf8)
            out.append(contentsOf: "]]>".utf8)
        case .processingInstruction(let s):
            out.append(contentsOf: "<?".utf8)
            out.append(contentsOf: s.utf8)
            out.append(contentsOf: "?>".utf8)
        }
    }

    private static func appendElement(_ el: XElement, to out: inout [UInt8]) {
        out.append(0x3C) // <
        out.append(contentsOf: el.name.utf8)
        for attr in el.attributes {
            out.append(0x20) // ' '
            out.append(contentsOf: attr.name.utf8)
            out.append(0x3D) // =
            out.append(0x22) // "
            appendEscapedAttributeValue(attr.value, to: &out)
            out.append(0x22) // "
        }
        if el.children.isEmpty {
            out.append(0x2F) // /
            out.append(0x3E) // >
        } else {
            out.append(0x3E) // >
            for child in el.children {
                appendNode(child, to: &out)
            }
            out.append(0x3C) // <
            out.append(0x2F) // /
            out.append(contentsOf: el.name.utf8)
            out.append(0x3E) // >
        }
    }

    private static func appendEscapedAttributeValue(_ s: String, to out: inout [UInt8]) {
        let utf8 = Array(s.utf8)
        var copyStart = 0
        for i in 0..<utf8.count {
            let replacement: StaticString?
            switch utf8[i] {
            case 0x26: replacement = "&amp;"
            case 0x3C: replacement = "&lt;"
            case 0x3E: replacement = "&gt;"
            case 0x22: replacement = "&quot;"
            case 0x09: replacement = "&#9;"
            case 0x0A: replacement = "&#10;"
            case 0x0D: replacement = "&#13;"
            default: replacement = nil
            }
            if let rep = replacement {
                if i > copyStart {
                    out.append(contentsOf: utf8[copyStart..<i])
                }
                rep.withUTF8Buffer { buf in
                    out.append(contentsOf: buf)
                }
                copyStart = i + 1
            }
        }
        if copyStart < utf8.count {
            out.append(contentsOf: utf8[copyStart..<utf8.count])
        }
    }

    private static func appendEscapedText(_ s: String, to out: inout [UInt8]) {
        let utf8 = Array(s.utf8)
        var copyStart = 0
        for i in 0..<utf8.count {
            let replacement: StaticString?
            switch utf8[i] {
            case 0x26: replacement = "&amp;"
            case 0x3C: replacement = "&lt;"
            case 0x3E: replacement = "&gt;"
            case 0x0D: replacement = "&#13;"
            default: replacement = nil
            }
            if let rep = replacement {
                if i > copyStart {
                    out.append(contentsOf: utf8[copyStart..<i])
                }
                rep.withUTF8Buffer { buf in
                    out.append(contentsOf: buf)
                }
                copyStart = i + 1
            }
        }
        if copyStart < utf8.count {
            out.append(contentsOf: utf8[copyStart..<utf8.count])
        }
    }
}
