import XCTest
@testable import RoomcraftCore

final class MCPHTTPTests: XCTestCase {
    private func makeServer() -> MCPServer {
        let pingTool = MCPTool(
            name: "echo",
            description: "Echo input",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(["text": .object(["type": .string("string")])]),
                "required": .array([.string("text")])
            ]),
            handler: { args in
                .text(args["text"]?.stringValue ?? "")
            }
        )
        return MCPServer(name: "roomcraft-test", version: "0.1.0", tools: [pingTool])
    }

    private func makeRequest(
        method: String = "POST",
        target: String = "/mcp",
        version: String = "HTTP/1.1",
        headers: [(String, String)] = [],
        body: String = ""
    ) -> Data {
        let bodyData = Data(body.utf8)
        var lines = ["\(method) \(target) \(version)"]
        var hasContentLength = false
        for (k, v) in headers {
            if k.lowercased() == "content-length" { hasContentLength = true }
            lines.append("\(k): \(v)")
        }
        if !bodyData.isEmpty && !hasContentLength {
            lines.append("Content-Length: \(bodyData.count)")
        }
        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        data.append(bodyData)
        return data
    }

    private func parseResponse(_ data: Data) throws -> (statusLine: String, headers: [String: String], body: Data) {
        let sep = Data("\r\n\r\n".utf8)
        let range = try XCTUnwrap(data.range(of: sep))
        let headerStr = try XCTUnwrap(String(data: data[..<range.lowerBound], encoding: .utf8))
        let lines = headerStr.components(separatedBy: "\r\n")
        let statusLine = try XCTUnwrap(lines.first)
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[name] = value
            }
        }
        let body = Data(data[range.upperBound...])
        return (statusLine, headers, body)
    }

    func testIsCompleteFraming() {
        XCTAssertFalse(MCPHTTP.isComplete(Data("POST /mcp HTTP/1.1\r\nHost: localhost\r\n".utf8)))
        XCTAssertTrue(MCPHTTP.isComplete(Data("GET /mcp HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8)))

        let partial = Data("POST /mcp HTTP/1.1\r\ncOnTeNt-LeNgTh: 10\r\n\r\nhello".utf8)
        XCTAssertFalse(MCPHTTP.isComplete(partial))

        let complete = Data("POST /mcp HTTP/1.1\r\ncOnTeNt-LeNgTh: 5\r\n\r\nhello".utf8)
        XCTAssertTrue(MCPHTTP.isComplete(complete))
    }

    func testPostMCPReturns200WithJSON() async throws {
        let server = makeServer()
        let rpc = #"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"echo","arguments":{"text":"salut"}}}"#
        let req = makeRequest(headers: [("Host", "127.0.0.1:47800"), ("Content-Type", "application/json")], body: rpc)
        let resData = await MCPHTTP.respond(to: req, server: server)
        let res = try parseResponse(resData)

        XCTAssertEqual(res.statusLine, "HTTP/1.1 200 OK")
        XCTAssertEqual(res.headers["content-type"], "application/json")
        XCTAssertEqual(res.headers["connection"], "close")
        XCTAssertEqual(res.headers["content-length"], "\(res.body.count)")

        let json = try JSONDecoder().decode(JSONValue.self, from: res.body)
        XCTAssertEqual(json["id"], .number(1))
        XCTAssertEqual(json["result"]?["content"], .array([.object(["type": .string("text"), "text": .string("salut")])]))
    }

    func testPostMCPNotificationReturns202EmptyBody() async throws {
        let server = makeServer()
        let notif = #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#
        let req = makeRequest(headers: [("Host", "localhost")], body: notif)
        let resData = await MCPHTTP.respond(to: req, server: server)
        let res = try parseResponse(resData)

        XCTAssertEqual(res.statusLine, "HTTP/1.1 202 Accepted")
        XCTAssertEqual(res.headers["content-length"], "0")
        XCTAssertEqual(res.headers["connection"], "close")
        XCTAssertTrue(res.body.isEmpty)
    }

    func testCaseInsensitiveHeadersAndExactContentLengthSlice() async throws {
        let server = makeServer()
        let rpc = #"{"jsonrpc":"2.0","id":2,"method":"ping"}"#
        let rawString = "POST /mcp HTTP/1.1\r\ncOnTeNt-lEnGtH: \(rpc.utf8.count)\r\noRiGiN: http://localhost:3000\r\n\r\n\(rpc)TRAILING_JUNK"
        let resData = await MCPHTTP.respond(to: Data(rawString.utf8), server: server)
        let res = try parseResponse(resData)

        XCTAssertEqual(res.statusLine, "HTTP/1.1 200 OK")
        let json = try JSONDecoder().decode(JSONValue.self, from: res.body)
        XCTAssertEqual(json["id"], .number(2))
        XCTAssertEqual(json["result"], .object([:]))
    }

    func testGetMCPReturns405() async throws {
        let server = makeServer()
        let req = makeRequest(method: "GET", target: "/mcp", headers: [("Host", "127.0.0.1")])
        let resData = await MCPHTTP.respond(to: req, server: server)
        let res = try parseResponse(resData)

        XCTAssertEqual(res.statusLine, "HTTP/1.1 405 Method Not Allowed")
        XCTAssertEqual(res.headers["connection"], "close")
        XCTAssertEqual(res.headers["content-length"], "\(res.body.count)")
    }

    func testUnknownPathReturns404() async throws {
        let server = makeServer()
        let req = makeRequest(method: "POST", target: "/other", headers: [("Host", "127.0.0.1")], body: "{}")
        let resData = await MCPHTTP.respond(to: req, server: server)
        let res = try parseResponse(resData)

        XCTAssertEqual(res.statusLine, "HTTP/1.1 404 Not Found")
        XCTAssertEqual(res.headers["connection"], "close")
        XCTAssertEqual(res.headers["content-length"], "\(res.body.count)")
    }

    func testInvalidRequestsReturn400() async throws {
        let server = makeServer()

        let malformed = await MCPHTTP.respond(to: Data("NOT_HTTP\r\n\r\n".utf8), server: server)
        let res1 = try parseResponse(malformed)
        XCTAssertEqual(res1.statusLine, "HTTP/1.1 400 Bad Request")
        XCTAssertEqual(res1.headers["connection"], "close")
        XCTAssertEqual(res1.headers["content-length"], "\(res1.body.count)")

        let badVersion = makeRequest(version: "HTTP/2.0", body: "{}")
        let res2 = try parseResponse(await MCPHTTP.respond(to: badVersion, server: server))
        XCTAssertEqual(res2.statusLine, "HTTP/1.1 400 Bad Request")

        let truncated = Data("POST /mcp HTTP/1.1\r\nContent-Length: 50\r\n\r\nshort".utf8)
        let res3 = try parseResponse(await MCPHTTP.respond(to: truncated, server: server))
        XCTAssertEqual(res3.statusLine, "HTTP/1.1 400 Bad Request")

        let negativeCL = Data("POST /mcp HTTP/1.1\r\nContent-Length: -1\r\n\r\n".utf8)
        let res4 = try parseResponse(await MCPHTTP.respond(to: negativeCL, server: server))
        XCTAssertEqual(res4.statusLine, "HTTP/1.1 400 Bad Request")
    }

    func testOriginValidationPreventsDNSRebinding() async throws {
        let server = makeServer()
        let rpc = #"{"jsonrpc":"2.0","id":9,"method":"ping"}"#

        let evilReq = makeRequest(headers: [("Origin", "https://evil.example.com")], body: rpc)
        let evilRes = try parseResponse(await MCPHTTP.respond(to: evilReq, server: server))
        XCTAssertEqual(evilRes.statusLine, "HTTP/1.1 403 Forbidden")
        XCTAssertEqual(evilRes.headers["connection"], "close")
        XCTAssertEqual(evilRes.headers["content-length"], "\(evilRes.body.count)")

        let lookalikeReq = makeRequest(headers: [("Origin", "http://localhost.attacker.com")], body: rpc)
        let lookalikeRes = try parseResponse(await MCPHTTP.respond(to: lookalikeReq, server: server))
        XCTAssertEqual(lookalikeRes.statusLine, "HTTP/1.1 403 Forbidden")

        let loopbackReq = makeRequest(headers: [("Origin", "http://127.0.0.1:5173")], body: rpc)
        let loopbackRes = try parseResponse(await MCPHTTP.respond(to: loopbackReq, server: server))
        XCTAssertEqual(loopbackRes.statusLine, "HTTP/1.1 200 OK")
    }

    func testQueryStringOnMCPPathStillRoutes() async throws {
        let server = makeServer()
        let rpc = #"{"jsonrpc":"2.0","id":10,"method":"ping"}"#
        let req = makeRequest(target: "/mcp?session=1", body: rpc)
        let res = try parseResponse(await MCPHTTP.respond(to: req, server: server))
        XCTAssertEqual(res.statusLine, "HTTP/1.1 200 OK")
    }
}
