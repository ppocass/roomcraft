import Foundation
import RoomcraftCore

enum SessionCommands {
    static func run(_ command: String, _ args: [String]) async {
        switch command {
        case "mcp":
            guard args.count == 1 else {
                fail("usage: roomcraft mcp <file.sh3d>")
            }
            let url = URL(fileURLWithPath: args[0])
            let session: HomeSession
            do {
                session = try HomeSession.open(url: url)
            } catch {
                fail("Failed to open '\(args[0])': \(error)")
            }
            let server = MCPServer(
                name: "roomcraft",
                version: "0.1.0",
                tools: SceneTools.tools(for: session)
            )
            await MCPStdio.run(server)
        default:
            fail(usage)
        }
    }
}
