import Foundation

enum XMLParse {
    static func parse(_ data: Data) throws -> XDocument {
        var parser = Parser(bytes: Array(data))
        return try parser.parseDocument()
    }
}

private struct Parser {
    let bytes: [UInt8]
    var index: Int = 0
    var line: Int = 1

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    var isAtEnd: Bool {
        index >= bytes.count
    }

    mutating func advance() {
        if bytes[index] == 0x0A {
            line += 1
        }
        index += 1
    }

    mutating func advance(by count: Int) {
        let end = index + count
        var j = index
        while j < end {
            if bytes[j] == 0x0A {
                line += 1
            }
            j += 1
        }
        index = end
    }

    func startsWith(_ ascii: StaticString) -> Bool {
        let count = ascii.utf8CodeUnitCount
        guard index + count <= bytes.count else { return false }
        return ascii.withUTF8Buffer { buf in
            for k in 0..<count {
                if bytes[index + k] != buf[k] {
                    return false
                }
            }
            return true
        }
    }

    static func isWhitespace(_ b: UInt8) -> Bool {
        b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D
    }

    mutating func skipWhitespace() {
        while index < bytes.count && Self.isWhitespace(bytes[index]) {
            advance()
        }
    }

    mutating func consumeWhitespaceString() -> String {
        let start = index
        while index < bytes.count && Self.isWhitespace(bytes[index]) {
            advance()
        }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    func error(_ message: String, at errorLine: Int? = nil) -> XMLCodecError {
        .malformed(line: errorLine ?? line, message: message)
    }

    // MARK: - Document

    mutating func parseDocument() throws -> XDocument {
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            index = 3
        }

        var declaration: String? = nil
        if startsWith("<?xml") {
            let afterPrefix = index + 5
            if afterPrefix < bytes.count && (Self.isWhitespace(bytes[afterPrefix]) || (bytes[afterPrefix] == 0x3F && afterPrefix + 1 < bytes.count && bytes[afterPrefix + 1] == 0x3E)) {
                declaration = try parseRawDeclaration()
            }
        }

        var doctype: String? = nil
        var prolog: [XNode] = []
        var root: XElement? = nil

        while !isAtEnd {
            let b = bytes[index]
            if Self.isWhitespace(b) {
                prolog.append(.text(consumeWhitespaceString()))
            } else if b == 0x3C {
                if startsWith("<!--") {
                    prolog.append(.comment(try parseComment()))
                } else if startsWith("<?") {
                    prolog.append(.processingInstruction(try parseProcessingInstruction()))
                } else if startsWith("<!DOCTYPE") {
                    if doctype != nil {
                        throw error("Duplicate DOCTYPE declaration")
                    }
                    // Serialization emits "\n" + doctype before prolog; drop whitespace-only text immediately before DOCTYPE so round-trip is lossless.
                    if let last = prolog.last, case .text(let ws) = last, ws.utf8.allSatisfy(Self.isWhitespace) {
                        prolog.removeLast()
                    }
                    doctype = try parseDoctype()
                } else if startsWith("</") || startsWith("<![CDATA[") {
                    throw error("Unexpected token before root element")
                } else {
                    root = try parseElement()
                    break
                }
            } else {
                throw error("Unexpected text before root element")
            }
        }

        guard let rootElement = root else {
            throw error("Missing root element")
        }

        var epilog: [XNode] = []
        while !isAtEnd {
            let b = bytes[index]
            if Self.isWhitespace(b) {
                epilog.append(.text(consumeWhitespaceString()))
            } else if b == 0x3C {
                if startsWith("<!--") {
                    epilog.append(.comment(try parseComment()))
                } else if startsWith("<?") {
                    epilog.append(.processingInstruction(try parseProcessingInstruction()))
                } else {
                    throw error("Unexpected content after root element")
                }
            } else {
                throw error("Unexpected text after root element")
            }
        }

        return XDocument(
            declaration: declaration,
            doctype: doctype,
            prolog: prolog,
            root: rootElement,
            epilog: epilog
        )
    }

    // MARK: - Prolog / Misc

    mutating func parseRawDeclaration() throws -> String {
        let start = index
        let startLine = line
        advance(by: 5) // <?xml
        while index + 1 < bytes.count {
            if bytes[index] == 0x3F && bytes[index + 1] == 0x3E {
                advance(by: 2)
                return String(decoding: bytes[start..<index], as: UTF8.self)
            }
            advance()
        }
        throw error("Unclosed XML declaration", at: startLine)
    }

    mutating func parseDoctype() throws -> String {
        let start = index
        let startLine = line
        advance(by: 9) // <!DOCTYPE

        var quote: UInt8? = nil
        var bracketDepth = 0

        while !isAtEnd {
            let b = bytes[index]
            if let q = quote {
                if b == q {
                    quote = nil
                }
                advance()
            } else if bracketDepth > 0 && startsWith("<!--") {
                _ = try parseComment()
            } else if b == 0x22 || b == 0x27 { // " or '
                quote = b
                advance()
            } else if b == 0x5B { // [
                bracketDepth += 1
                advance()
            } else if b == 0x5D { // ]
                if bracketDepth > 0 {
                    bracketDepth -= 1
                }
                advance()
            } else if b == 0x3E && bracketDepth == 0 { // >
                advance()
                return String(decoding: bytes[start..<index], as: UTF8.self)
            } else {
                advance()
            }
        }
        throw error("Unclosed DOCTYPE", at: startLine)
    }

    mutating func parseComment() throws -> String {
        let startLine = line
        advance(by: 4) // <!--
        let contentStart = index
        while index + 2 < bytes.count {
            if bytes[index] == 0x2D && bytes[index + 1] == 0x2D && bytes[index + 2] == 0x3E {
                let result = String(decoding: bytes[contentStart..<index], as: UTF8.self)
                advance(by: 3)
                return result
            }
            advance()
        }
        throw error("Unclosed comment", at: startLine)
    }

    mutating func parseProcessingInstruction() throws -> String {
        let startLine = line
        advance(by: 2) // <?
        let contentStart = index
        while index + 1 < bytes.count {
            if bytes[index] == 0x3F && bytes[index + 1] == 0x3E {
                let result = String(decoding: bytes[contentStart..<index], as: UTF8.self)
                advance(by: 2)
                return result
            }
            advance()
        }
        throw error("Unclosed processing instruction", at: startLine)
    }

    mutating func parseCDATA() throws -> String {
        let startLine = line
        advance(by: 9) // <![CDATA[
        let contentStart = index
        while index + 2 < bytes.count {
            if bytes[index] == 0x5D && bytes[index + 1] == 0x5D && bytes[index + 2] == 0x3E {
                let result = String(decoding: bytes[contentStart..<index], as: UTF8.self)
                advance(by: 3)
                return result
            }
            advance()
        }
        throw error("Unclosed CDATA section", at: startLine)
    }

    // MARK: - Elements

    mutating func parseName() throws -> String {
        let start = index
        while !isAtEnd {
            let b = bytes[index]
            if Self.isWhitespace(b) || b == 0x3E || b == 0x2F || b == 0x3D || b == 0x3C {
                break
            }
            advance()
        }
        if index == start {
            throw error("Expected XML name")
        }
        return String(decoding: bytes[start..<index], as: UTF8.self)
    }

    mutating func parseElement() throws -> XElement {
        let startLine = line
        advance() // <
        let name = try parseName()
        var attributes: [XAttribute] = []

        while true {
            skipWhitespace()
            guard !isAtEnd else {
                throw error("Unclosed start tag <\(name)>", at: startLine)
            }
            let b = bytes[index]
            if b == 0x2F { // /
                advance()
                guard !isAtEnd && bytes[index] == 0x3E else {
                    throw error("Expected '>' after '/' in <\(name)>")
                }
                advance()
                return XElement(name: name, attributes: attributes, children: [])
            } else if b == 0x3E { // >
                advance()
                break
            } else {
                let attrName = try parseName()
                skipWhitespace()
                guard !isAtEnd && bytes[index] == 0x3D else {
                    throw error("Expected '=' after attribute '\(attrName)'")
                }
                advance()
                skipWhitespace()
                guard !isAtEnd && (bytes[index] == 0x22 || bytes[index] == 0x27) else {
                    throw error("Expected quote for attribute '\(attrName)'")
                }
                let quote = bytes[index]
                advance()
                let attrValue = try parseAttributeValue(quote: quote)
                attributes.append(XAttribute(attrName, attrValue))
            }
        }

        var children: [XNode] = []
        while !isAtEnd {
            if bytes[index] == 0x3C { // <
                if startsWith("</") {
                    let closeLine = line
                    advance(by: 2)
                    let closeName = try parseName()
                    skipWhitespace()
                    guard !isAtEnd && bytes[index] == 0x3E else {
                        throw error("Expected '>' in closing tag </\(closeName)>", at: closeLine)
                    }
                    advance()
                    guard closeName == name else {
                        throw error("Mismatched closing tag </\(closeName)> for <\(name)>", at: closeLine)
                    }
                    return XElement(name: name, attributes: attributes, children: children)
                } else if startsWith("<!--") {
                    children.append(.comment(try parseComment()))
                } else if startsWith("<![CDATA[") {
                    children.append(.cdata(try parseCDATA()))
                } else if startsWith("<?") {
                    children.append(.processingInstruction(try parseProcessingInstruction()))
                } else {
                    children.append(.element(try parseElement()))
                }
            } else {
                children.append(.text(try parseText()))
            }
        }

        throw error("Unclosed element <\(name)>", at: startLine)
    }

    mutating func parseAttributeValue(quote: UInt8) throws -> String {
        let startLine = line
        let sliceStart = index
        var copyStart = index
        var buffer: [UInt8]? = nil

        while !isAtEnd {
            let b = bytes[index]
            if b == quote {
                let end = index
                advance()
                if var buf = buffer {
                    if end > copyStart {
                        buf.append(contentsOf: bytes[copyStart..<end])
                    }
                    return String(decoding: buf, as: UTF8.self)
                } else {
                    return String(decoding: bytes[sliceStart..<end], as: UTF8.self)
                }
            } else if b == 0x26 { // &
                if buffer == nil {
                    buffer = []
                }
                if index > copyStart {
                    buffer!.append(contentsOf: bytes[copyStart..<index])
                }
                try appendDecodedEntity(to: &buffer!)
                copyStart = index
            } else {
                advance()
            }
        }
        throw error("Unclosed attribute value", at: startLine)
    }

    mutating func parseText() throws -> String {
        let sliceStart = index
        var buffer: [UInt8]? = nil
        var copyStart = index

        while !isAtEnd {
            let b = bytes[index]
            if b == 0x3C { // <
                break
            } else if b == 0x26 { // &
                if buffer == nil {
                    buffer = []
                }
                if index > copyStart {
                    buffer!.append(contentsOf: bytes[copyStart..<index])
                }
                try appendDecodedEntity(to: &buffer!)
                copyStart = index
            } else {
                advance()
            }
        }

        if var buf = buffer {
            if index > copyStart {
                buf.append(contentsOf: bytes[copyStart..<index])
            }
            return String(decoding: buf, as: UTF8.self)
        } else {
            return String(decoding: bytes[sliceStart..<index], as: UTF8.self)
        }
    }

    mutating func appendDecodedEntity(to buffer: inout [UInt8]) throws {
        let entityLine = line
        advance() // &
        let start = index
        while !isAtEnd {
            let b = bytes[index]
            if b == 0x3B { // ;
                let end = index
                advance()
                try decodeEntityBody(bytes[start..<end], into: &buffer, at: entityLine)
                return
            } else if b == 0x3C || b == 0x26 || Self.isWhitespace(b) {
                throw error("Malformed entity", at: entityLine)
            }
            advance()
        }
        throw error("Unterminated entity", at: entityLine)
    }

    func decodeEntityBody(_ slice: ArraySlice<UInt8>, into buffer: inout [UInt8], at entityLine: Int) throws {
        let count = slice.count
        guard count > 0 else {
            throw error("Empty entity", at: entityLine)
        }
        let s = slice.startIndex
        if slice[s] == 0x23 { // #
            guard count >= 2 else {
                throw error("Empty numeric character reference", at: entityLine)
            }
            let codePoint: UInt32
            if slice[s + 1] == 0x78 || slice[s + 1] == 0x58 { // x or X
                guard count >= 3 else {
                    throw error("Empty hex character reference", at: entityLine)
                }
                var val: UInt32 = 0
                for idx in (s + 2)..<slice.endIndex {
                    let b = slice[idx]
                    let digit: UInt32
                    if b >= 0x30 && b <= 0x39 {
                        digit = UInt32(b - 0x30)
                    } else if b >= 0x61 && b <= 0x66 {
                        digit = UInt32(b - 0x61 + 10)
                    } else if b >= 0x41 && b <= 0x46 {
                        digit = UInt32(b - 0x41 + 10)
                    } else {
                        throw error("Invalid hex character reference", at: entityLine)
                    }
                    guard val <= 0x10_FFFF / 16 else {
                        throw error("Character reference out of range", at: entityLine)
                    }
                    val = val * 16 + digit
                }
                codePoint = val
            } else {
                var val: UInt32 = 0
                for idx in (s + 1)..<slice.endIndex {
                    let b = slice[idx]
                    guard b >= 0x30 && b <= 0x39 else {
                        throw error("Invalid decimal character reference", at: entityLine)
                    }
                    let digit = UInt32(b - 0x30)
                    guard val <= 0x10_FFFF else {
                        throw error("Character reference out of range", at: entityLine)
                    }
                    val = val * 10 + digit
                }
                codePoint = val
            }
            guard let scalar = UnicodeScalar(codePoint) else {
                throw error("Invalid Unicode scalar \(codePoint)", at: entityLine)
            }
            buffer.append(contentsOf: scalar.utf8)
            return
        }

        switch String(decoding: slice, as: UTF8.self) {
        case "lt":
            buffer.append(0x3C)
        case "gt":
            buffer.append(0x3E)
        case "amp":
            buffer.append(0x26)
        case "quot":
            buffer.append(0x22)
        case "apos":
            buffer.append(0x27)
        default:
            let name = String(decoding: slice, as: UTF8.self)
            throw error("Unknown entity &\(name);", at: entityLine)
        }
    }
}
