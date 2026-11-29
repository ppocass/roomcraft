import Foundation

/// Arbitrary JSON. Numbers are Double; integers that fit print without ".0".
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws { fatalError("TODO: JSONValue.init(from:)") }
    public func encode(to encoder: Encoder) throws { fatalError("TODO: JSONValue.encode") }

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

    public init(name: String, version: String, tools: [MCPTool]) {
        fatalError("TODO: MCPServer.init")
    }

    /// Replaces the tool set; queues a notifications/tools/list_changed for `pendingNotifications()`.
    public func setTools(_ tools: [MCPTool]) { fatalError("TODO: setTools") }

    /// One raw message in, raw response out (nil when nothing to answer).
    public func handle(_ message: Data) async -> Data? { fatalError("TODO: handle") }

    /// Server-initiated notifications waiting to be sent (drained by the transport).
    public func pendingNotifications() -> [Data] { fatalError("TODO: pendingNotifications") }
}

public enum MCPStdio {
    /// Newline-delimited JSON on stdin/stdout until EOF. Logs only to stderr. Flushes after each line.
    public static func run(_ server: MCPServer) async { fatalError("TODO: MCPStdio.run") }
}
