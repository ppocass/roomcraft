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
  roomcraft mcp <file.sh3d>                        MCP stdio server editing this file (SceneTools)
  roomcraft export-obj <in.sh3d> <out.obj>         3D scene as OBJ + MTL (same name .mtl)
  roomcraft place-furniture <in> <out> <recipe.json> <x> <y> [angleDeg]   bake + place a custom piece
  roomcraft template <cabinet|table> <width> <height> <depth> > recipe.json
  roomcraft add-walls <in> <out> [--closed] x1 y1 x2 y2 ...
  roomcraft add-room-at <in> <out> <x> <y> [name]
  roomcraft delete <in> <out> <id>...
  roomcraft duplicate <in> <out> <dx> <dy> <id>...
  roomcraft group <in> <out> <name> <id>...
  roomcraft ungroup <in> <out> <groupId>
  roomcraft move-piece-id <in> <out> <id> <x> <y> [angleDeg]
  roomcraft set-background <in|-> <out> <image> <scaleCm> <x1> <y1> <x2> <y2> [xOrigin yOrigin [levelId]]
  roomcraft catalog-search <index.json> <query...>
  roomcraft catalog-place <index.json> <packages-dir> <in.sh3d|-> <out.sh3d> <catalogId|all:<library>>...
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
case "mcp":
    await SessionCommands.run(command, rest)
case "export-obj":
    SceneCommands.run(command, rest)
case "place-furniture", "template":
    FurnitureCommands.run(command, rest)
case "add-walls", "add-room-at", "delete", "duplicate", "group", "ungroup", "move-piece-id":
    EditCommands.run(command, rest)
case "set-background":
    BackgroundCommands.run(rest)
case "catalog-search", "catalog-place":
    CatalogCommands.run(command, rest)
default:
    fail(usage)
}
