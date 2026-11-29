import Foundation
import RoomcraftCore

// roomcraft <command> ...   Each command group lives in its own file.
let args = Array(CommandLine.arguments.dropFirst())
let usage = """
usage:
  roomcraft summary <file.sh3d>                    JSON summary (same keys as scripts/sh3d-oracle.sh summary)
  roomcraft resave <in.sh3d> <out.sh3d>            open + save without change
  roomcraft move-piece <in> <out> <name> <x> <y>   move the first piece with this name
  roomcraft set-baseboard <in> <out> <wallIndex> <left|right> <height> <thickness> <RRGGBB>
  roomcraft wall-outlines <file.sh3d>              JSON {wallId: [[x,y],...]}
  roomcraft mcp-demo                               MCP stdio server with demo tools echo/add
"""
func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}
guard let command = args.first else { fail(usage) }
let rest = Array(args.dropFirst())
switch command {
case "summary", "resave", "move-piece", "set-baseboard":
    HomeCommands.run(command, rest)
case "wall-outlines":
    GeometryCommands.run(command, rest)
case "mcp-demo":
    await MCPCommands.run(command, rest)
default:
    fail(usage)
}
