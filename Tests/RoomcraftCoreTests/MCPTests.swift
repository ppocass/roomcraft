import XCTest
@testable import RoomcraftCore

private struct TestToolError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

final class MCPTests: XCTestCase {
    private func makeServer() -> MCPServer {
        let echo = MCPTool(
            name: "echo",
            description: "Echo text",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(["text": .object(["type": .string("string")])]),
                "required": .array([.string("text")])
            ]),
            handler: { args in
                .text(args["text"]?.stringValue ?? "")
            }
        )
        let boom = MCPTool(
            name: "boom",
            description: "Throws an error",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
                "required": .array([])
            ]),
            handler: { _ in
                throw TestToolError("kaboom")
            }
        )
        return MCPServer(name: "test-server", version: "1.2.3", tools: [echo, boom])
    }

    private func decode(_ data: Data?) throws -> JSONValue {
        let unwrapped = try XCTUnwrap(data)
        return try JSONDecoder().decode(JSONValue.self, from: unwrapped)
    }

    private func raw(_ s: String) -> Data {
        Data(s.utf8)
    }

    func testInitializeVersionNegotiation() async throws {
        let server = makeServer()

        let supported = await server.handle(raw(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"c","version":"1"}}}"#))
        let res1 = try decode(supported)
        XCTAssertEqual(res1["id"], .number(1))
        XCTAssertEqual(res1["result"]?["protocolVersion"], .string("2025-03-26"))
        XCTAssertEqual(res1["result"]?["serverInfo"]?["name"], .string("test-server"))
        XCTAssertEqual(res1["result"]?["serverInfo"]?["version"], .string("1.2.3"))
        XCTAssertEqual(res1["result"]?["capabilities"]?["tools"]?["listChanged"], .bool(true))

        let unsupported = await server.handle(raw(#"{"jsonrpc":"2.0","id":"init-2","method":"initialize","params":{"protocolVersion":"1999-01-01"}}"#))
        let res2 = try decode(unsupported)
        XCTAssertEqual(res2["id"], .string("init-2"))
        XCTAssertEqual(res2["result"]?["protocolVersion"], .string(MCPServer.supportedVersions[0]))
    }

    func testToolsList() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#))
        let res = try decode(out)
        guard case .array(let tools)? = res["result"]?["tools"] else {
            return XCTFail("Expected tools array")
        }
        XCTAssertEqual(tools.count, 2)
        XCTAssertEqual(tools[0]["name"], .string("echo"))
        XCTAssertEqual(tools[0]["description"], .string("Echo text"))
        XCTAssertEqual(tools[0]["inputSchema"]?["type"], .string("object"))
    }

    func testToolsCallSuccess() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"text":"hello"}}}"#))
        let res = try decode(out)
        XCTAssertEqual(res["id"], .number(3))
        XCTAssertEqual(res["result"]?["isError"], .bool(false))
        guard case .array(let content)? = res["result"]?["content"] else {
            return XCTFail("Expected content array")
        }
        XCTAssertEqual(content, [.object(["type": .string("text"), "text": .string("hello")])])
    }

    func testToolsCallUnknownTool() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"missing","arguments":{}}}"#))
        let res = try decode(out)
        XCTAssertEqual(res["id"], .number(4))
        XCTAssertEqual(res["error"]?["code"], .number(-32602))
    }

    func testToolsCallThrowingTool() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"{"jsonrpc":"2.0","id":"s5","method":"tools/call","params":{"name":"boom","arguments":{}}}"#))
        let res = try decode(out)
        XCTAssertEqual(res["id"], .string("s5"))
        XCTAssertNil(res["error"])
        XCTAssertEqual(res["result"]?["isError"], .bool(true))
        guard case .array(let content)? = res["result"]?["content"] else {
            return XCTFail("Expected content array")
        }
        XCTAssertEqual(content.first?["type"], .string("text"))
        XCTAssertEqual(content.first?["text"], .string("kaboom"))
    }

    func testUnknownMethod() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"{"jsonrpc":"2.0","id":6,"method":"does/not/exist"}"#))
        let res = try decode(out)
        XCTAssertEqual(res["id"], .number(6))
        XCTAssertEqual(res["error"]?["code"], .number(-32601))
    }

    func testInvalidJSON() async throws {
        let server = makeServer()
        let out = await server.handle(raw("not valid json"))
        let res = try decode(out)
        XCTAssertEqual(res["id"], .null)
        XCTAssertEqual(res["error"]?["code"], .number(-32700))
    }

    func testMissingJsonRpcField() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"{"id":7,"method":"ping"}"#))
        let res = try decode(out)
        XCTAssertEqual(res["id"], .number(7))
        XCTAssertEqual(res["error"]?["code"], .number(-32600))
    }

    func testNotificationReturnsNil() async {
        let server = makeServer()
        let out = await server.handle(raw(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))
        XCTAssertNil(out)
    }

    func testBatchRequests() async throws {
        let server = makeServer()
        let out = await server.handle(raw(#"[{"jsonrpc":"2.0","id":8,"method":"ping"},{"jsonrpc":"2.0","method":"notifications/initialized"}]"#))
        let res = try decode(out)
        guard case .array(let items)? = Optional(res) else {
            return XCTFail("Expected array response")
        }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items[0]["id"], .number(8))
        XCTAssertEqual(items[0]["result"], .object([:]))

        let notifOnly = await server.handle(raw(#"[{"jsonrpc":"2.0","method":"notifications/initialized"}]"#))
        XCTAssertNil(notifOnly)
    }

    func testSetToolsQueuesNotification() async throws {
        let server = makeServer()
        let initialPending = await server.pendingNotifications()
        XCTAssertTrue(initialPending.isEmpty)

        let pingTool = MCPTool(
            name: "only",
            description: "Only tool",
            inputSchema: .object(["type": .string("object")]),
            handler: { _ in .text("ok") }
        )
        await server.setTools([pingTool])

        let notes = await server.pendingNotifications()
        XCTAssertEqual(notes.count, 1)
        let decodedNote = try decode(notes[0])
        XCTAssertEqual(decodedNote["jsonrpc"], .string("2.0"))
        XCTAssertEqual(decodedNote["method"], .string("notifications/tools/list_changed"))

        let afterDrain = await server.pendingNotifications()
        XCTAssertTrue(afterDrain.isEmpty)

        let listOut = await server.handle(raw(#"{"jsonrpc":"2.0","id":9,"method":"tools/list"}"#))
        let listRes = try decode(listOut)
        guard case .array(let tools)? = listRes["result"]?["tools"] else {
            return XCTFail("Expected tools array")
        }
        XCTAssertEqual(tools.count, 1)
        XCTAssertEqual(tools[0]["name"], .string("only"))
    }

    func testJSONValueIntegersAndRoundTrip() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let decoder = JSONDecoder()

        let value: JSONValue = .object([
            "nullVal": .null,
            "boolTrue": .bool(true),
            "boolFalse": .bool(false),
            "intVal": .number(42),
            "negInt": .number(-7),
            "floatVal": .number(2.5),
            "str": .string("a/b"),
            "arr": .array([.number(1), .bool(true), .string("x")])
        ])

        let data = try encoder.encode(value)
        let jsonString = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(jsonString.contains("\n"))
        XCTAssertTrue(jsonString.contains(#""intVal":42"#))
        XCTAssertTrue(jsonString.contains(#""negInt":-7"#))
        XCTAssertTrue(jsonString.contains(#""floatVal":2.5"#))
        XCTAssertTrue(jsonString.contains(#""str":"a/b""#))
        XCTAssertFalse(jsonString.contains("42.0"))

        let decoded = try decoder.decode(JSONValue.self, from: data)
        XCTAssertEqual(decoded, value)
    }
}
