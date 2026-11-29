import Foundation

public enum HomeSessionError: Error, LocalizedError, Sendable {
    case noSaveURL

    public var errorDescription: String? {
        switch self {
        case .noSaveURL:
            return "No file URL associated with this session"
        }
    }
}

/// One open home, shared by the UI windows and the MCP server. All edits go through `apply`, so every change
/// (from a window or from an agent) lands on the same undo/redo stack and is broadcast to observers.
public actor HomeSession {
    private struct DocumentState: Equatable, Sendable {
        var doc: Sh3dDocument

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.doc.home == rhs.doc.home &&
            lhs.doc.appMeta == rhs.doc.appMeta &&
            lhs.doc.archive == rhs.doc.archive
        }
    }

    public private(set) var document: Sh3dDocument
    public private(set) var url: URL?

    private var history: UndoHistory<DocumentState>
    private var revision: Int = 0
    private var observers: [UUID: AsyncStream<Int>.Continuation] = [:]

    public init(document: Sh3dDocument, url: URL? = nil) {
        self.document = document
        self.url = url
        self.history = UndoHistory(DocumentState(doc: document))
    }

    public static func open(url: URL) throws -> HomeSession {
        let doc = try Sh3dDocument.open(url: url)
        return HomeSession(document: doc, url: url)
    }

    public func snapshot() throws -> HomeSnapshot {
        try document.snapshot
    }

    /// Runs `change` on a copy of document.home; if it throws, nothing changes. If the result differs,
    /// pushes it on the undo history with `label` and notifies observers. Returns true if something changed.
    @discardableResult
    public func apply(_ label: String, _ change: @Sendable (inout XDocument) throws -> Void) throws -> Bool {
        try applyDocument(label) { doc in
            try change(&doc.home)
        }
    }

    /// Same as apply but for the whole document (used for bakes that add archive content + app-meta).
    @discardableResult
    public func applyDocument(_ label: String, _ change: @Sendable (inout Sh3dDocument) throws -> Void) throws -> Bool {
        var copy = document
        try change(&copy)
        let nextState = DocumentState(doc: copy)
        guard nextState != history.current else {
            return false
        }
        history.push(nextState, label: label)
        document = copy
        notifyObservers()
        return true
    }

    public var canUndo: Bool { history.canUndo }
    public var canRedo: Bool { history.canRedo }
    public var undoLabel: String? { history.undoLabel }
    public var redoLabel: String? { history.redoLabel }

    @discardableResult
    public func undo() -> Bool {
        guard history.undo() else { return false }
        document = history.current.doc
        notifyObservers()
        return true
    }

    @discardableResult
    public func redo() -> Bool {
        guard history.redo() else { return false }
        document = history.current.doc
        notifyObservers()
        return true
    }

    /// Saves to `url` (or the session url); the session url becomes the target. Throws if no url.
    public func save(to url: URL? = nil) throws {
        let target = url ?? self.url
        guard let target else {
            throw HomeSessionError.noSaveURL
        }
        try document.saveAndRebase(to: target)
        history.replaceCurrent(DocumentState(doc: document))
        self.url = target
        notifyObservers()
    }

    /// A new stream that yields a value after every change, undo or redo (revision number, starting at 1).
    public func changes() -> AsyncStream<Int> {
        let id = UUID()
        return AsyncStream { continuation in
            observers[id] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeObserver(id) }
            }
        }
    }

    private func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    private func notifyObservers() {
        revision += 1
        let rev = revision
        for continuation in observers.values {
            continuation.yield(rev)
        }
    }
}

/// MCP tools bound to a session. Units: centimeters and degrees in the tool API (converted to radians in Home.xml).
/// Tool names (all present): get_summary, list_levels, list_walls, list_rooms, list_furniture, get_element,
/// move_furniture, rotate_furniture, resize_furniture, move_wall, set_baseboard, rename_room, set_attribute,
/// undo, redo, save.
/// Every result is one text content holding compact JSON. Errors (unknown id, ambiguous name, bad value)
/// are thrown so the client gets isError true with a readable message.
public enum SceneTools {
    public static func tools(for session: HomeSession) -> [MCPTool] {
        buildTools(for: session)
    }
}
