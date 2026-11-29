import Foundation

/// HTTP/1.1 framing and routing for MCPServer over POST /mcp (Streamable HTTP).
/// Pure Foundation implementation (tested on Linux, used by Network.framework server on macOS).
public enum MCPHTTP {
    private static let headerTerminator = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n

    /// Returns true once the full header block and all Content-Length body bytes are present.
    /// Malformed Content-Length values also return true so `respond` can emit 400 immediately.
    public static func isComplete(_ buffer: Data) -> Bool {
        guard let terminatorRange = buffer.range(of: headerTerminator) else {
            return false
        }
        let headerData = buffer[..<terminatorRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return true
        }
        let lines = headerString.components(separatedBy: "\r\n")
        var contentLength: Int?
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            if name == "content-length" {
                let raw = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                guard let parsed = Int(raw), parsed >= 0 else {
                    return true
                }
                if let existing = contentLength, existing != parsed {
                    return true
                }
                contentLength = parsed
            }
        }
        let expectedBodyLength = contentLength ?? 0
        let bodyStart = terminatorRange.upperBound
        return buffer.count >= bodyStart + expectedBodyLength
    }

    /// Parses one HTTP/1.1 request, enforces Origin localhost/127.0.0.1, routes POST /mcp to `server.handle`,
    /// and formats an HTTP/1.1 response with Content-Length and Connection: close.
    public static func respond(to request: Data, server: MCPServer) async -> Data {
        guard let parsed = parseRequest(request) else {
            return buildResponse(status: "400 Bad Request")
        }

        if let origin = parsed.headers["origin"] {
            if !isAllowedOrigin(origin) {
                return buildResponse(status: "403 Forbidden")
            }
        }

        guard parsed.path == "/mcp" else {
            return buildResponse(status: "404 Not Found")
        }

        guard parsed.method == "POST" else {
            return buildResponse(
                status: "405 Method Not Allowed",
                extraHeaders: [("Allow", "POST")]
            )
        }

        if let responseJSON = await server.handle(parsed.body) {
            return buildResponse(
                status: "200 OK",
                extraHeaders: [("Content-Type", "application/json")],
                body: responseJSON
            )
        } else {
            return buildResponse(status: "202 Accepted")
        }
    }

    private struct ParsedRequest {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private static func parseRequest(_ data: Data) -> ParsedRequest? {
        guard let terminatorRange = data.range(of: headerTerminator) else {
            return nil
        }
        let headerData = data[..<terminatorRange.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return nil
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return nil
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            return nil
        }
        let method = String(parts[0])
        let target = String(parts[1])
        let version = String(parts[2])

        guard !method.isEmpty,
              method.allSatisfy({ $0.isASCII && $0.isUppercase }),
              target.hasPrefix("/"),
              version.hasPrefix("HTTP/1.") else {
            return nil
        }

        let path: String
        if let q = target.firstIndex(of: "?") {
            path = String(target[..<q])
        } else {
            path = target
        }

        var headers: [String: String] = [:]
        var contentLength: Int?

        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else {
                return nil
            }
            let rawName = String(line[..<colon])
            guard !rawName.isEmpty,
                  rawName.allSatisfy({ !$0.isWhitespace }) else {
                return nil
            }
            let name = rawName.lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)

            if name == "content-length" {
                guard let parsed = Int(value), parsed >= 0 else {
                    return nil
                }
                if let existing = contentLength, existing != parsed {
                    return nil
                }
                contentLength = parsed
            }
            headers[name] = value
        }

        let expectedBodyLength = contentLength ?? 0
        let bodyStart = terminatorRange.upperBound
        guard data.count >= bodyStart + expectedBodyLength else {
            return nil
        }
        let body = Data(data[bodyStart..<(bodyStart + expectedBodyLength)])
        return ParsedRequest(method: method, path: path, headers: headers, body: body)
    }

    private static func isAllowedOrigin(_ origin: String) -> Bool {
        guard let components = URLComponents(string: origin),
              let host = components.host?.lowercased() else {
            return false
        }
        return host == "localhost" || host == "127.0.0.1"
    }

    private static func buildResponse(
        status: String,
        extraHeaders: [(String, String)] = [],
        body: Data = Data()
    ) -> Data {
        var headerLines = ["HTTP/1.1 \(status)"]
        for (name, value) in extraHeaders {
            headerLines.append("\(name): \(value)")
        }
        headerLines.append("Content-Length: \(body.count)")
        headerLines.append("Connection: close")

        let headerString = headerLines.joined(separator: "\r\n") + "\r\n\r\n"
        var response = Data(headerString.utf8)
        response.append(body)
        return response
    }
}
