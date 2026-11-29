import Foundation

/// One open home, shared by the UI windows and the MCP server. All edits go through `apply`, so every change
/// (from a window or from an agent) lands on the same undo/redo stack and is broadcast to observers.
public actor HomeSession {
    public private(set) var document: Sh3dDocument
    public private(set) var url: URL?

    public init(document: Sh3dDocument, url: URL? = nil) {
        fatalError("TODO: HomeSession.init")
    }

    public static func open(url: URL) throws -> HomeSession {
        fatalError("TODO: HomeSession.open")
    }

    public func snapshot() throws -> HomeSnapshot { fatalError("TODO: snapshot") }

    /// Runs `change` on a copy of document.home; if it throws, nothing changes. If the result differs,
    /// pushes it on the undo history with `label` and notifies observers. Returns true if something changed.
    @discardableResult
    public func apply(_ label: String, _ change: @Sendable (inout XDocument) throws -> Void) throws -> Bool {
        fatalError("TODO: apply")
    }

    /// Same as apply but for the whole document (used for bakes that add archive content + app-meta).
    @discardableResult
    public func applyDocument(_ label: String, _ change: @Sendable (inout Sh3dDocument) throws -> Void) throws -> Bool {
        fatalError("TODO: applyDocument")
    }

    public var canUndo: Bool { fatalError("TODO") }
    public var canRedo: Bool { fatalError("TODO") }
    public var undoLabel: String? { fatalError("TODO") }
    public var redoLabel: String? { fatalError("TODO") }
    @discardableResult public func undo() -> Bool { fatalError("TODO: undo") }
    @discardableResult public func redo() -> Bool { fatalError("TODO: redo") }

    /// Saves to `url` (or the session url); the session url becomes the target. Throws if no url.
    public func save(to url: URL? = nil) throws { fatalError("TODO: save") }

    /// A new stream that yields a value after every change, undo or redo (revision number, starting at 1).
    public func changes() -> AsyncStream<Int> { fatalError("TODO: changes") }
}

/// MCP tools bound to a session. Units: centimeters and degrees in the tool API (converted to radians in Home.xml).
/// Tool names (all present): get_summary, list_levels, list_walls, list_rooms, list_furniture, get_element,
/// move_furniture, rotate_furniture, resize_furniture, move_wall, set_baseboard, rename_room, set_attribute,
/// undo, redo, save.
/// Every result is one text content holding compact JSON. Errors (unknown id, ambiguous name, bad value)
/// are thrown so the client gets isError true with a readable message.
public enum SceneTools {
    public static func tools(for session: HomeSession) -> [MCPTool] {
        fatalError("TODO: SceneTools.tools")
    }
}
