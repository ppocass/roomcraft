import Foundation

/// An opened .sh3d file. Rules (evidence in docs/sh3d-format-notes.md):
/// - "Home.xml" is required (HomeError.noHomeXML otherwise); SH3D 7.5 GUI prefers it over "Home".
/// - save, when `home` and `appMeta` are unchanged since open: the original archive is written back as-is
///   (same entries, same order, same bytes; "Home" kept).
/// - save, when something changed:
///     * "Home.xml" = XMLCodec.serialize(home), in place;
///     * "Home" (stale Java serialization) is removed;
///     * "ContentDigests" is rebuilt for every content entry (everything except Home, Home.xml, ContentDigests,
///       app-meta.json and directory entries): text "ContentDigests-Version: 1.0\n\n" then for each content
///       unit "Name: <unit>\nSHA-1-Digest: <base64 sha1>\n\n". A unit is a root-level file (digest of its bytes) or a
///       top-level directory "N/" (unit name = the entry path of the file referenced by Home.xml if exactly one
///       model/icon/planIcon/texture attribute points inside it, else "N/"; digest = SHA-1 of the concatenation of all
///       files under "N/" in sorted path order). Match exactly what f2-furniture.sh3d contains;
///     * "app-meta.json" written if appMeta != nil, removed if nil;
///     * other entries copied unchanged, original order kept, new entries appended.
public struct Sh3dDocument: Sendable {
    public var archive: Sh3dArchive          // as opened (content entries live here)
    public var home: XDocument               // edit this
    public var appMeta: Data?                // raw JSON of "app-meta.json" (Roomcraft-only data), nil if absent

    public static let appMetaEntry = "app-meta.json"

    public static func open(data: Data) throws -> Sh3dDocument {
        fatalError("TODO: Sh3dDocument.open(data:)")
    }

    public static func open(url: URL) throws -> Sh3dDocument {
        try open(data: Data(contentsOf: url))
    }

    public var snapshot: HomeSnapshot {
        get throws { try HomeSnapshot(xml: home) }
    }

    /// True when home or appMeta differ from what was opened.
    public var isModified: Bool {
        fatalError("TODO: Sh3dDocument.isModified")
    }

    /// Adds a model bundle (e.g. ["model.obj": ..., "model.mtl": ...]) under a new top-level directory named with the
    /// smallest free integer ("0", "1", ...), returns that directory name ("3"). Files keep their relative paths.
    public mutating func addContentBundle(_ files: [String: Data]) -> String {
        fatalError("TODO: Sh3dDocument.addContentBundle")
    }

    public func saveData() throws -> Data {
        fatalError("TODO: Sh3dDocument.saveData")
    }

    public func save(to url: URL) throws {
        fatalError("TODO: Sh3dDocument.save(to:)")
    }
}

/// Linear undo/redo over whole states (XDocument is a value type: snapshots are cheap and always correct).
public struct UndoHistory<State: Equatable & Sendable>: Sendable {
    public private(set) var current: State
    public let limit: Int

    public init(_ initial: State, limit: Int = 200) {
        fatalError("TODO: UndoHistory.init")
    }

    /// Records a new state. Ignored if equal to current. Clears redo. Drops the oldest beyond `limit`.
    public mutating func push(_ state: State, label: String) {
        fatalError("TODO: UndoHistory.push")
    }

    public var canUndo: Bool { fatalError("TODO") }
    public var canRedo: Bool { fatalError("TODO") }
    public var undoLabel: String? { fatalError("TODO") }   // label of the change that undo() would revert
    public var redoLabel: String? { fatalError("TODO") }

    @discardableResult public mutating func undo() -> Bool { fatalError("TODO: undo") }
    @discardableResult public mutating func redo() -> Bool { fatalError("TODO: redo") }
}
