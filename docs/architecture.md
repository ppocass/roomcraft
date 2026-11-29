# Roomcraft architecture (socle 29/11/2026)

RoomcraftCore (pure Swift, Linux-testable), layered bottom-up:

| Layer | Folder | Role |
|---|---|---|
| Archive | `Sources/RoomcraftCore/Archive` | `Sh3dArchive`: lossless ZIP entries (ZIPFoundation) |
| XML | `Sources/RoomcraftCore/XML` | `XMLCodec` + `XDocument`: lossless Home.xml tree (own parser, attribute order kept) |
| Mesh | `Sources/RoomcraftCore/Mesh` | `ObjMesh`, `MtlLibrary`: OBJ/MTL read/write |
| Home (wave 2) | `Sources/RoomcraftCore/Home` | typed views (levels, walls, rooms, furniture, doors/windows) editing the XML tree in place; `Sh3dDocument` open/save |
| Edit (wave 2) | `Sources/RoomcraftCore/Edit` | commands + undo/redo, used by UI and MCP |

Rules
- The XML tree is the source of truth: anything Roomcraft does not understand stays untouched.
- Unmodified archive entries are copied byte-for-byte.
- Contract tests `*ContractTests.swift` define each layer; they are not edited by implementers.
- `tools/sh3d-oracle`: Java harness using the real Sweet Home 3D jar to make fixtures and check our output.
  Findings about the format live in `docs/sh3d-format-notes.md`.
