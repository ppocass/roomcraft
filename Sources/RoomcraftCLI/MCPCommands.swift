import Foundation
import RoomcraftCore

private struct DemoError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

enum MCPCommands {
    static func run(_ command: String, _ args: [String]) async {
        guard command == "mcp-demo" else {
            fail("unknown command: \(command)")
        }

        let echoTool = MCPTool(
            name: "echo",
            description: "Echoes the provided text",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "text": .object(["type": .string("string")])
                ]),
                "required": .array([.string("text")])
            ]),
            handler: { arguments in
                guard let text = arguments["text"]?.stringValue else {
                    throw DemoError("missing 'text' string argument")
                }
                return .text(text)
            }
        )

        let addTool = MCPTool(
            name: "add",
            description: "Adds two numbers",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([
                    "a": .object(["type": .string("number")]),
                    "b": .object(["type": .string("number")])
                ]),
                "required": .array([.string("a"), .string("b")])
            ]),
            handler: { arguments in
                guard let a = arguments["a"]?.numberValue, let b = arguments["b"]?.numberValue else {
                    throw DemoError("missing 'a' or 'b' number argument")
                }
                let sum = a + b
                let formatted: String
                if sum.isFinite, sum >= Double(Int64.min), sum < Double(Int64.max), sum.rounded() == sum {
                    formatted = String(Int64(sum))
                } else {
                    formatted = String(sum)
                }
                return .text(formatted)
            }
        )

        let failTool = MCPTool(
            name: "fail",
            description: "Always fails with a demo error",
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object([:]),
                "required": .array([])
            ]),
            handler: { _ in
                throw DemoError("demo failure")
            }
        )

        let server = MCPServer(
            name: "roomcraft-demo",
            version: "0.1.0",
            tools: [echoTool, addTool, failTool]
        )
        await MCPStdio.run(server)
    }
}
