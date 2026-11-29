import Foundation

/// Arbitrary JSON. Numbers are Double; integers that fit print without ".0".
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let b):
            try container.encode(b)
        case .number(let n):
            if n.isFinite, n >= Double(Int64.min), n < Double(Int64.max), n.rounded() == n {
                try container.encode(Int64(n))
            } else {
                try container.encode(n)
            }
        case .string(let s):
            try container.encode(s)
        case .array(let a):
            try container.encode(a)
        case .object(let o):
            try container.encode(o)
        }
    }

    public subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] } else { return nil }
    }
    public var stringValue: String? { if case .string(let s) = self { return s } else { return nil } }
    public var numberValue: Double? { if case .number(let n) = self { return n } else { return nil } }
}

public enum MCPContent: Equatable, Sendable {
    case text(String)                         // {"type":"text","text":...}
}

public struct MCPToolResult: Equatable, Sendable {
    public var content: [MCPContent]
    public var isError: Bool
    public init(content: [MCPContent], isError: Bool = false) { self.content = content; self.isError = isError }
    public static func text(_ s: String) -> MCPToolResult { MCPToolResult(content: [.text(s)]) }
}

public struct MCPTool: Sendable {
    public var name: String
    public var description: String
    public var inputSchema: JSONValue         // JSON Schema object
    public var handler: @Sendable (JSONValue) async throws -> MCPToolResult
    public init(name: String, description: String, inputSchema: JSONValue,
                handler: @escaping @Sendable (JSONValue) async throws -> MCPToolResult) {
        self.name = name; self.description = description; self.inputSchema = inputSchema; self.handler = handler
    }
}

/// Transport-agnostic MCP server (JSON-RPC 2.0). Spec revision 2025-06-18.
/// Methods: initialize, notifications/initialized, ping, tools/list, tools/call.
/// initialize: answers protocolVersion = the client's if in supportedVersions, else supportedVersions[0];
///   capabilities {"tools":{"listChanged":true}}, serverInfo {name, version}.
/// Errors: -32700 parse error (id null), -32600 invalid request, -32601 method not found,
///   -32602 invalid params (unknown tool name, missing params). A throwing tool handler gives a normal result
///   with isError true and the error text, not a JSON-RPC error.
/// Notifications (no id) never get a response. Batches (JSON array) answered with an array (omitted if empty).
public actor MCPServer {
    public static let supportedVersions = ["2025-06-18", "2025-03-26", "2024-11-05"]
    public let name: String
    public let version: String
    private var tools: [MCPTool]
    private var queuedNotifications: [Data] = []

    public init(name: String, version: String, tools: [MCPTool]) {
        self.name = name
        self.version = version
        self.tools = tools
    }

    /// Replaces the tool set; queues a notifications/tools/list_changed for `pendingNotifications()`.
    public func setTools(_ tools: [MCPTool]) {
        self.tools = tools
        let note: JSONValue = .object([
            "jsonrpc": .string("2.0"),
            "method": .string("notifications/tools/list_changed")
        ])
        if let data = try? Self.encodeJSON(note) {
            queuedNotifications.append(data)
        }
    }

    /// One raw message in, raw response out (nil when nothing to answer).
    public func handle(_ message: Data) async -> Data? {
        let decoded: JSONValue
        do {
            decoded = try JSONDecoder().decode(JSONValue.self, from: message)
        } catch {
            return try? Self.encodeJSON(Self.errorResponse(id: .null, code: -32700, message: "Parse error"))
        }

        switch decoded {
        case .array(let items):
            if items.isEmpty {
                return try? Self.encodeJSON(Self.errorResponse(id: .null, code: -32600, message: "Invalid Request"))
            }
            var responses: [JSONValue] = []
            for item in items {
                if let res = await handleSingle(item) {
                    responses.append(res)
                }
            }
            if responses.isEmpty {
                return nil
            }
            return try? Self.encodeJSON(.array(responses))
        case .object:
            guard let res = await handleSingle(decoded) else { return nil }
            return try? Self.encodeJSON(res)
        default:
            return try? Self.encodeJSON(Self.errorResponse(id: .null, code: -32600, message: "Invalid Request"))
        }
    }

    /// Server-initiated notifications waiting to be sent (drained by the transport).
    public func pendingNotifications() -> [Data] {
        let result = queuedNotifications
        queuedNotifications.removeAll()
        return result
    }

    private func handleSingle(_ value: JSONValue) async -> JSONValue? {
        guard case .object(let obj) = value else {
            return Self.errorResponse(id: .null, code: -32600, message: "Invalid Request")
        }

        let rawId = obj["id"]
        let validId: JSONValue?
        if let rawId {
            switch rawId {
            case .number, .string, .null:
                validId = rawId
            default:
                return Self.errorResponse(id: .null, code: -32600, message: "Invalid Request")
            }
        } else {
            validId = nil
        }

        guard case .string("2.0")? = obj["jsonrpc"] else {
            return Self.errorResponse(id: validId ?? .null, code: -32600, message: "Invalid Request")
        }

        guard case .string(let method)? = obj["method"] else {
            return Self.errorResponse(id: validId ?? .null, code: -32600, message: "Invalid Request")
        }

        guard let id = validId else {
            return nil
        }

        let params = obj["params"]
        switch method {
        case "initialize":
            let clientVersion = params?["protocolVersion"]?.stringValue
            let chosenVersion = (clientVersion != nil && Self.supportedVersions.contains(clientVersion!))
                ? clientVersion!
                : Self.supportedVersions[0]
            return Self.successResponse(id: id, result: .object([
                "protocolVersion": .string(chosenVersion),
                "capabilities": .object([
                    "tools": .object(["listChanged": .bool(true)])
                ]),
                "serverInfo": .object([
                    "name": .string(name),
                    "version": .string(version)
                ])
            ]))

        case "notifications/initialized", "ping":
            return Self.successResponse(id: id, result: .object([:]))

        case "tools/list":
            let toolList: [JSONValue] = tools.map { tool in
                .object([
                    "name": .string(tool.name),
                    "description": .string(tool.description),
                    "inputSchema": tool.inputSchema
                ])
            }
            return Self.successResponse(id: id, result: .object(["tools": .array(toolList)]))

        case "tools/call":
            guard let params, case .object = params, let toolName = params["name"]?.stringValue else {
                return Self.errorResponse(id: id, code: -32602, message: "Invalid params: missing tool name")
            }
            guard let tool = tools.first(where: { $0.name == toolName }) else {
                return Self.errorResponse(id: id, code: -32602, message: "Unknown tool: \(toolName)")
            }
            let arguments = params["arguments"] ?? .object([:])
            do {
                let result = try await tool.handler(arguments)
                return Self.successResponse(id: id, result: Self.encodeToolResult(result))
            } catch {
                let msg = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
                return Self.successResponse(id: id, result: Self.encodeToolResult(MCPToolResult(content: [.text(msg)], isError: true)))
            }

        default:
            return Self.errorResponse(id: id, code: -32601, message: "Method not found: \(method)")
        }
    }

    private static func encodeToolResult(_ result: MCPToolResult) -> JSONValue {
        let content: [JSONValue] = result.content.map { item in
            switch item {
            case .text(let s):
                return .object([
                    "type": .string("text"),
                    "text": .string(s)
                ])
            }
        }
        return .object([
            "content": .array(content),
            "isError": .bool(result.isError)
        ])
    }

    private static func successResponse(id: JSONValue, result: JSONValue) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "result": result
        ])
    }

    private static func errorResponse(id: JSONValue, code: Int, message: String) -> JSONValue {
        .object([
            "jsonrpc": .string("2.0"),
            "id": id,
            "error": .object([
                "code": .number(Double(code)),
                "message": .string(message)
            ])
        ])
    }

    private static func encodeJSON(_ value: JSONValue) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }
}

public enum MCPStdio {
    /// Newline-delimited JSON on stdin/stdout until EOF. Logs only to stderr. Flushes after each line.
    public static func run(_ server: MCPServer) async {
        let stdout = FileHandle.standardOutput
        let newline = Data([0x0A])

        while let line = readLine(strippingNewline: true) {
            if line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }
            let input = Data(line.utf8)
            if let response = await server.handle(input) {
                stdout.write(response)
                stdout.write(newline)
                try? stdout.synchronize()
            }
            for notification in await server.pendingNotifications() {
                stdout.write(notification)
                stdout.write(newline)
                try? stdout.synchronize()
            }
        }
    }
}
