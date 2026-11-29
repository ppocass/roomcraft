import Foundation

private enum SceneToolError: Error, LocalizedError, Sendable {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let msg): return msg
        }
    }
}

internal func buildTools(for session: HomeSession) -> [MCPTool] {
    [
        MCPTool(
            name: "get_summary",
            description: "Get a summary of the open home (counts and undo/redo state).",
            inputSchema: schema(properties: [:], required: []),
            handler: { _ in
                let snap = try await session.snapshot()
                let canUndo = await session.canUndo
                let canRedo = await session.canRedo
                return try jsonResult(.object([
                    "name": snap.name.map(JSONValue.string) ?? .null,
                    "walls": .number(Double(snap.walls.count)),
                    "rooms": .number(Double(snap.rooms.count)),
                    "furniture": .number(Double(snap.pieces.count)),
                    "levels": .number(Double(snap.levels.count)),
                    "labels": .number(Double(snap.labels.count)),
                    "dimensionLines": .number(Double(snap.dimensionLines.count)),
                    "canUndo": .bool(canUndo),
                    "canRedo": .bool(canRedo)
                ]))
            }
        ),

        MCPTool(
            name: "list_levels",
            description: "List all levels in the home.",
            inputSchema: schema(properties: [:], required: []),
            handler: { _ in
                let snap = try await session.snapshot()
                let levels = snap.levels.map { level in
                    JSONValue.object([
                        "id": .string(level.id),
                        "name": .string(level.name),
                        "elevation": .number(level.elevation),
                        "height": .number(level.height)
                    ])
                }
                return try jsonResult(.object(["levels": .array(levels)]))
            }
        ),

        MCPTool(
            name: "list_walls",
            description: "List walls, optionally filtered by level id.",
            inputSchema: schema(
                properties: [
                    "level": prop("string", "Optional level id filter.")
                ],
                required: []
            ),
            handler: { args in
                let levelFilter = try optionalString(args, "level")
                let snap = try await session.snapshot()
                let walls = snap.walls
                    .filter { levelFilter == nil || $0.level == levelFilter }
                    .map(encodeWall)
                return try jsonResult(.object(["walls": .array(walls)]))
            }
        ),

        MCPTool(
            name: "list_rooms",
            description: "List rooms with area in cm^2, optionally filtered by level id.",
            inputSchema: schema(
                properties: [
                    "level": prop("string", "Optional level id filter.")
                ],
                required: []
            ),
            handler: { args in
                let levelFilter = try optionalString(args, "level")
                let snap = try await session.snapshot()
                let rooms = snap.rooms
                    .filter { levelFilter == nil || $0.level == levelFilter }
                    .map(encodeRoom)
                return try jsonResult(.object(["rooms": .array(rooms)]))
            }
        ),

        MCPTool(
            name: "list_furniture",
            description: "List furniture pieces (including doors, windows, lights), angles in degrees.",
            inputSchema: schema(
                properties: [
                    "level": prop("string", "Optional level id filter."),
                    "name": prop("string", "Optional exact piece name filter.")
                ],
                required: []
            ),
            handler: { args in
                let levelFilter = try optionalString(args, "level")
                let nameFilter = try optionalString(args, "name")
                let snap = try await session.snapshot()
                let items = snap.pieces
                    .filter { piece in
                        (levelFilter == nil || piece.level == levelFilter) &&
                        (nameFilter == nil || piece.name == nameFilter)
                    }
                    .map(encodePiece)
                return try jsonResult(.object(["furniture": .array(items)]))
            }
        ),

        MCPTool(
            name: "get_element",
            description: "Get raw XML tag name and attributes for an element by id.",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Element id.")
                ],
                required: ["id"]
            ),
            handler: { args in
                let id = try requiredString(args, "id")
                let doc = await session.document.home
                guard let el = doc.element(id: id) else {
                    throw SceneToolError.message("Unknown element id: \(id)")
                }
                return try jsonResult(encodeElement(id: id, element: el))
            }
        ),

        MCPTool(
            name: "move_furniture",
            description: "Move a furniture piece by absolute x/y/elevation or relative dx/dy (in cm).",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Piece id."),
                    "name": prop("string", "Piece name (used if id is omitted)."),
                    "x": prop("number", "Absolute X coordinate in cm."),
                    "y": prop("number", "Absolute Y coordinate in cm."),
                    "dx": prop("number", "Relative X offset in cm."),
                    "dy": prop("number", "Relative Y offset in cm."),
                    "elevation": prop("number", "Absolute elevation in cm.")
                ],
                required: []
            ),
            handler: { args in
                let snap = try await session.snapshot()
                let piece = try resolvePiece(args: args, in: snap)
                let x = try optionalNumber(args, "x")
                let y = try optionalNumber(args, "y")
                let dx = try optionalNumber(args, "dx")
                let dy = try optionalNumber(args, "dy")
                let elevation = try optionalNumber(args, "elevation")

                guard x != nil || y != nil || dx != nil || dy != nil || elevation != nil else {
                    throw SceneToolError.message("move_furniture requires at least one of x, y, dx, dy, or elevation")
                }

                let newX = x ?? (piece.x + (dx ?? 0))
                let newY = y ?? (piece.y + (dy ?? 0))
                let pieceId = piece.id
                let label = "Deplacer \(piece.name ?? piece.id)"

                try await session.apply(label) { doc in
                    try doc.movePiece(id: pieceId, x: newX, y: newY)
                    if let elevation {
                        try doc.updateElement(id: pieceId) { el in
                            el.setAttribute("elevation", sh3dNumber(elevation))
                        }
                    }
                }

                let updated = try await findPiece(id: pieceId, in: session)
                return try jsonResult(encodePiece(updated))
            }
        ),

        MCPTool(
            name: "rotate_furniture",
            description: "Rotate a furniture piece by absolute angle or relative dangle (in degrees).",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Piece id."),
                    "name": prop("string", "Piece name (used if id is omitted)."),
                    "angle": prop("number", "Absolute angle in degrees."),
                    "dangle": prop("number", "Relative angle delta in degrees.")
                ],
                required: []
            ),
            handler: { args in
                let snap = try await session.snapshot()
                let piece = try resolvePiece(args: args, in: snap)
                let angleDeg = try optionalNumber(args, "angle")
                let dangleDeg = try optionalNumber(args, "dangle")

                guard angleDeg != nil || dangleDeg != nil else {
                    throw SceneToolError.message("rotate_furniture requires angle or dangle")
                }

                let currentDeg = piece.angle * 180.0 / .pi
                let newDeg = angleDeg ?? (currentDeg + (dangleDeg ?? 0))
                let newRad = newDeg * .pi / 180.0
                let pieceId = piece.id
                let x = piece.x
                let y = piece.y
                let label = "Pivoter \(piece.name ?? piece.id)"

                try await session.apply(label) { doc in
                    try doc.movePiece(id: pieceId, x: x, y: y, angle: newRad)
                }

                let updated = try await findPiece(id: pieceId, in: session)
                return try jsonResult(encodePiece(updated))
            }
        ),

        MCPTool(
            name: "resize_furniture",
            description: "Resize a furniture piece (width, depth, height in cm).",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Piece id."),
                    "name": prop("string", "Piece name (used if id is omitted)."),
                    "width": prop("number", "New width in cm."),
                    "depth": prop("number", "New depth in cm."),
                    "height": prop("number", "New height in cm.")
                ],
                required: []
            ),
            handler: { args in
                let snap = try await session.snapshot()
                let piece = try resolvePiece(args: args, in: snap)
                let width = try optionalNumber(args, "width")
                let depth = try optionalNumber(args, "depth")
                let height = try optionalNumber(args, "height")

                guard width != nil || depth != nil || height != nil else {
                    throw SceneToolError.message("resize_furniture requires at least one of width, depth, or height")
                }

                let newW = width ?? piece.width
                let newD = depth ?? piece.depth
                let newH = height ?? piece.height
                guard newW > 0, newD > 0, newH > 0 else {
                    throw SceneToolError.message("Dimensions must be positive")
                }

                let pieceId = piece.id
                let label = "Redimensionner \(piece.name ?? piece.id)"

                try await session.apply(label) { doc in
                    try doc.resizePiece(id: pieceId, width: newW, depth: newD, height: newH)
                }

                let updated = try await findPiece(id: pieceId, in: session)
                return try jsonResult(encodePiece(updated))
            }
        ),

        MCPTool(
            name: "move_wall",
            description: "Move a wall's start and/or end point (in cm).",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Wall id."),
                    "start": pointProp("New start [x, y] in cm."),
                    "end": pointProp("New end [x, y] in cm.")
                ],
                required: ["id"]
            ),
            handler: { args in
                let id = try requiredString(args, "id")
                let start = try optionalPoint(args, "start")
                let end = try optionalPoint(args, "end")
                guard start != nil || end != nil else {
                    throw SceneToolError.message("move_wall requires start and/or end")
                }

                let snap = try await session.snapshot()
                guard let wall = snap.walls.first(where: { $0.id == id }) else {
                    throw SceneToolError.message("Unknown wall id: \(id)")
                }

                let newStart = start ?? wall.start
                let newEnd = end ?? wall.end

                try await session.apply("Deplacer mur \(id)") { doc in
                    try doc.moveWall(id: id, start: newStart, end: newEnd)
                }

                let updatedSnap = try await session.snapshot()
                guard let updated = updatedSnap.walls.first(where: { $0.id == id }) else {
                    throw SceneToolError.message("Unknown wall id: \(id)")
                }
                return try jsonResult(encodeWall(updated))
            }
        ),

        MCPTool(
            name: "set_baseboard",
            description: "Set or remove a baseboard on one side of a wall.",
            inputSchema: schema(
                properties: [
                    "wall_id": prop("string", "Wall id."),
                    "side": .object([
                        "type": .string("string"),
                        "enum": .array([.string("left"), .string("right")]),
                        "description": .string("Wall side: left or right.")
                    ]),
                    "height": prop("number", "Baseboard height in cm."),
                    "thickness": prop("number", "Baseboard thickness in cm."),
                    "color": prop("string", "Color as #RRGGBB hex string."),
                    "remove": prop("boolean", "Set true to remove the baseboard.")
                ],
                required: ["wall_id", "side"]
            ),
            handler: { args in
                let wallId = try requiredString(args, "wall_id")
                let sideStr = try requiredString(args, "side")
                guard let side = BaseboardSide(rawValue: sideStr) else {
                    throw SceneToolError.message("Invalid side '\(sideStr)': expected 'left' or 'right'")
                }

                let snap = try await session.snapshot()
                guard snap.walls.contains(where: { $0.id == wallId }) else {
                    throw SceneToolError.message("Unknown wall id: \(wallId)")
                }

                let remove = try optionalBool(args, "remove") ?? false
                if remove {
                    try await session.apply("Supprimer plinthe") { doc in
                        try doc.setBaseboard(wallId: wallId, side: side, nil)
                    }
                } else {
                    let height = try requiredNumber(args, "height")
                    let thickness = try requiredNumber(args, "thickness")
                    let colorHex = try optionalString(args, "color")
                    let colorValue = try colorHex.map(parseHexRGB)
                    let baseboard = HomeBaseboard(thickness: thickness, height: height, color: colorValue)
                    try await session.apply("Modifier plinthe") { doc in
                        try doc.setBaseboard(wallId: wallId, side: side, baseboard)
                    }
                }

                let updatedSnap = try await session.snapshot()
                guard let updated = updatedSnap.walls.first(where: { $0.id == wallId }) else {
                    throw SceneToolError.message("Unknown wall id: \(wallId)")
                }
                return try jsonResult(encodeWall(updated))
            }
        ),

        MCPTool(
            name: "rename_room",
            description: "Rename a room (or clear its name with null).",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Room id."),
                    "name": .object([
                        "type": .array([.string("string"), .string("null")]),
                        "description": .string("New room name, or null to clear.")
                    ])
                ],
                required: ["id", "name"]
            ),
            handler: { args in
                let id = try requiredString(args, "id")
                let name = try optionalNullableString(args, "name")
                let snap = try await session.snapshot()
                guard snap.rooms.contains(where: { $0.id == id }) else {
                    throw SceneToolError.message("Unknown room id: \(id)")
                }

                try await session.apply("Renommer piece \(id)") { doc in
                    try doc.renameRoom(id: id, name: name)
                }

                let updatedSnap = try await session.snapshot()
                guard let updated = updatedSnap.rooms.first(where: { $0.id == id }) else {
                    throw SceneToolError.message("Unknown room id: \(id)")
                }
                return try jsonResult(encodeRoom(updated))
            }
        ),

        MCPTool(
            name: "set_attribute",
            description: "Set or remove a raw XML attribute on any element by id.",
            inputSchema: schema(
                properties: [
                    "id": prop("string", "Element id."),
                    "name": prop("string", "Attribute name."),
                    "value": .object([
                        "type": .array([.string("string"), .string("null")]),
                        "description": .string("Attribute value, or null to remove.")
                    ])
                ],
                required: ["id", "name", "value"]
            ),
            handler: { args in
                let id = try requiredString(args, "id")
                let attrName = try requiredString(args, "name")
                let attrValue = try optionalNullableString(args, "value")

                try await session.apply("Modifier attribut \(attrName)") { doc in
                    try doc.updateElement(id: id) { el in
                        el.setAttribute(attrName, attrValue)
                    }
                }

                let doc = await session.document.home
                guard let el = doc.element(id: id) else {
                    throw SceneToolError.message("Unknown element id: \(id)")
                }
                return try jsonResult(encodeElement(id: id, element: el))
            }
        ),

        MCPTool(
            name: "undo",
            description: "Undo the last change.",
            inputSchema: schema(properties: [:], required: []),
            handler: { _ in
                let label = await session.undoLabel
                let undone = await session.undo()
                return try jsonResult(.object([
                    "undone": .bool(undone),
                    "label": undone ? (label.map(JSONValue.string) ?? .null) : .null
                ]))
            }
        ),

        MCPTool(
            name: "redo",
            description: "Redo the last undone change.",
            inputSchema: schema(properties: [:], required: []),
            handler: { _ in
                let label = await session.redoLabel
                let redone = await session.redo()
                return try jsonResult(.object([
                    "redone": .bool(redone),
                    "label": redone ? (label.map(JSONValue.string) ?? .null) : .null
                ]))
            }
        ),

        MCPTool(
            name: "save",
            description: "Save the home to disk (uses current file path if path is omitted).",
            inputSchema: schema(
                properties: [
                    "path": prop("string", "Optional destination file path.")
                ],
                required: []
            ),
            handler: { args in
                let path = try optionalString(args, "path")
                let target = path.map { URL(fileURLWithPath: $0) }
                try await session.save(to: target)
                let savedPath = await session.url?.path ?? ""
                return try jsonResult(.object(["saved": .string(savedPath)]))
            }
        )
    ]
}

// MARK: - JSON Schema Helpers

private func schema(properties: [String: JSONValue], required: [String]) -> JSONValue {
    .object([
        "type": .string("object"),
        "properties": .object(properties),
        "required": .array(required.map(JSONValue.string))
    ])
}

private func prop(_ type: String, _ description: String) -> JSONValue {
    .object([
        "type": .string(type),
        "description": .string(description)
    ])
}

private func pointProp(_ description: String) -> JSONValue {
    .object([
        "type": .string("array"),
        "items": .object(["type": .string("number")]),
        "minItems": .number(2),
        "maxItems": .number(2),
        "description": .string(description)
    ])
}

// MARK: - Argument Parsing

private func requiredString(_ args: JSONValue, _ key: String) throws -> String {
    guard let val = args[key]?.stringValue else {
        throw SceneToolError.message("Missing or invalid string parameter '\(key)'")
    }
    return val
}

private func optionalString(_ args: JSONValue, _ key: String) throws -> String? {
    guard let raw = args[key] else { return nil }
    if case .null = raw { return nil }
    guard case .string(let s) = raw else {
        throw SceneToolError.message("Parameter '\(key)' must be a string")
    }
    return s
}

private func optionalNullableString(_ args: JSONValue, _ key: String) throws -> String? {
    guard let raw = args[key] else { return nil }
    switch raw {
    case .null:
        return nil
    case .string(let s):
        return s
    default:
        throw SceneToolError.message("Parameter '\(key)' must be a string or null")
    }
}

private func requiredNumber(_ args: JSONValue, _ key: String) throws -> Double {
    guard let val = args[key]?.numberValue, val.isFinite else {
        throw SceneToolError.message("Missing or invalid number parameter '\(key)'")
    }
    return val
}

private func optionalNumber(_ args: JSONValue, _ key: String) throws -> Double? {
    guard let raw = args[key] else { return nil }
    if case .null = raw { return nil }
    guard case .number(let n) = raw, n.isFinite else {
        throw SceneToolError.message("Parameter '\(key)' must be a finite number")
    }
    return n
}

private func optionalBool(_ args: JSONValue, _ key: String) throws -> Bool? {
    guard let raw = args[key] else { return nil }
    if case .null = raw { return nil }
    guard case .bool(let b) = raw else {
        throw SceneToolError.message("Parameter '\(key)' must be a boolean")
    }
    return b
}

private func optionalPoint(_ args: JSONValue, _ key: String) throws -> PlanPoint? {
    guard let raw = args[key] else { return nil }
    if case .null = raw { return nil }
    guard case .array(let arr) = raw, arr.count == 2,
          let x = arr[0].numberValue, x.isFinite,
          let y = arr[1].numberValue, y.isFinite else {
        throw SceneToolError.message("Parameter '\(key)' must be [x, y]")
    }
    return PlanPoint(x: x, y: y)
}

private func parseHexRGB(_ raw: String) throws -> UInt32 {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let hex = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
    guard hex.count == 6, let rgb = UInt32(hex, radix: 16) else {
        throw SceneToolError.message("Invalid color '\(raw)': expected #RRGGBB")
    }
    return 0xFF00_0000 | rgb
}

// MARK: - Lookup Helpers

private func resolvePiece(args: JSONValue, in snap: HomeSnapshot) throws -> HomePiece {
    if let id = try optionalString(args, "id") {
        guard let piece = snap.pieces.first(where: { $0.id == id }) else {
            throw SceneToolError.message("Unknown piece id: \(id)")
        }
        return piece
    }
    if let name = try optionalString(args, "name") {
        let matches = snap.pieces.filter { $0.name == name }
        if matches.isEmpty {
            throw SceneToolError.message("Unknown piece name: \(name)")
        }
        if matches.count > 1 {
            let ids = matches.map(\.id).joined(separator: ", ")
            throw SceneToolError.message("Ambiguous piece name '\(name)', matching ids: \(ids)")
        }
        return matches[0]
    }
    throw SceneToolError.message("Provide either 'id' or 'name'")
}

private func findPiece(id: String, in session: HomeSession) async throws -> HomePiece {
    let snap = try await session.snapshot()
    guard let piece = snap.pieces.first(where: { $0.id == id }) else {
        throw SceneToolError.message("Unknown piece id: \(id)")
    }
    return piece
}

// MARK: - JSON Encoding

private func encodeWall(_ wall: HomeWall) -> JSONValue {
    let length = hypot(wall.end.x - wall.start.x, wall.end.y - wall.start.y)
    return .object([
        "id": .string(wall.id),
        "level": wall.level.map(JSONValue.string) ?? .null,
        "start": .array([.number(wall.start.x), .number(wall.start.y)]),
        "end": .array([.number(wall.end.x), .number(wall.end.y)]),
        "thickness": .number(wall.thickness),
        "height": wall.height.map(JSONValue.number) ?? .null,
        "length": .number(length),
        "leftBaseboard": wall.leftBaseboard.map(encodeBaseboard) ?? .null,
        "rightBaseboard": wall.rightBaseboard.map(encodeBaseboard) ?? .null
    ])
}

private func encodeBaseboard(_ bb: HomeBaseboard) -> JSONValue {
    let colorVal: JSONValue
    if let c = bb.color {
        let hex = String(c & 0x00FF_FFFF, radix: 16, uppercase: true)
        let padded = String(repeating: "0", count: max(0, 6 - hex.count)) + hex
        colorVal = .string("#\(padded)")
    } else {
        colorVal = .null
    }
    return .object([
        "thickness": .number(bb.thickness),
        "height": .number(bb.height),
        "color": colorVal
    ])
}

private func encodeRoom(_ room: HomeRoom) -> JSONValue {
    .object([
        "id": .string(room.id),
        "name": room.name.map(JSONValue.string) ?? .null,
        "level": room.level.map(JSONValue.string) ?? .null,
        "area": .number(Polygon2D.area(room.points)),
        "points": .array(room.points.map { .array([.number($0.x), .number($0.y)]) })
    ])
}

private func encodePiece(_ piece: HomePiece) -> JSONValue {
    .object([
        "id": .string(piece.id),
        "name": piece.name.map(JSONValue.string) ?? .null,
        "kind": .string(piece.kind.rawValue),
        "level": piece.level.map(JSONValue.string) ?? .null,
        "x": .number(piece.x),
        "y": .number(piece.y),
        "elevation": .number(piece.elevation),
        "angle": .number(piece.angle * 180.0 / .pi),
        "width": .number(piece.width),
        "depth": .number(piece.depth),
        "height": .number(piece.height)
    ])
}

private func encodeElement(id: String, element: XElement) -> JSONValue {
    var attrs: [String: JSONValue] = [:]
    for attr in element.attributes {
        attrs[attr.name] = .string(attr.value)
    }
    return .object([
        "id": .string(id),
        "name": .string(element.name),
        "attributes": .object(attrs)
    ])
}

private func jsonResult(_ value: JSONValue) throws -> MCPToolResult {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(value)
    guard let text = String(data: data, encoding: .utf8) else {
        throw SceneToolError.message("Failed to encode JSON response")
    }
    return .text(text)
}
