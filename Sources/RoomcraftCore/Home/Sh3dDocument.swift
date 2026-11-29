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

    private var initialArchive: Sh3dArchive
    private var initialHome: XDocument
    private var initialAppMeta: Data?

    public static let appMetaEntry = "app-meta.json"

    private init(archive: Sh3dArchive, home: XDocument, appMeta: Data?) {
        self.archive = archive
        self.home = home
        self.appMeta = appMeta
        self.initialArchive = archive
        self.initialHome = home
        self.initialAppMeta = appMeta
    }

    public static func open(data: Data) throws -> Sh3dDocument {
        let archive = try Sh3dArchive.read(data: data)
        guard let homeXMLData = archive["Home.xml"] else {
            throw HomeError.noHomeXML
        }
        let home = try XMLCodec.parse(homeXMLData)
        let appMeta = archive[appMetaEntry]
        return Sh3dDocument(archive: archive, home: home, appMeta: appMeta)
    }

    public static func open(url: URL) throws -> Sh3dDocument {
        try open(data: Data(contentsOf: url))
    }

    public var snapshot: HomeSnapshot {
        get throws { try HomeSnapshot(xml: home) }
    }

    /// True when home or appMeta differ from what was opened.
    public var isModified: Bool {
        home != initialHome || appMeta != initialAppMeta || archive != initialArchive
    }

    /// Adds a model bundle (e.g. ["model.obj": ..., "model.mtl": ...]) under a new top-level directory named with the
    /// smallest free integer ("0", "1", ...), returns that directory name ("3"). Files keep their relative paths.
    public mutating func addContentBundle(_ files: [String: Data]) -> String {
        var usedTopDirs = Set<String>()
        for entry in archive.entries {
            let top: String
            if let slash = entry.path.firstIndex(of: "/") {
                top = String(entry.path[..<slash])
            } else {
                top = entry.path
            }
            usedTopDirs.insert(top)
        }
        var index = 0
        while usedTopDirs.contains(String(index)) {
            index += 1
        }
        let dirName = String(index)
        for relPath in files.keys.sorted() {
            let trimmed = relPath.hasPrefix("/") ? String(relPath.dropFirst()) : relPath
            archive["\(dirName)/\(trimmed)"] = files[relPath]
        }
        return dirName
    }

    public func saveData() throws -> Data {
        try buildArchiveForSave().data()
    }

    /// Saves like save(to:), then makes what was written the new baseline: `archive` becomes the written archive
    /// (fresh Home.xml, no stale "Home", rebuilt ContentDigests) and isModified is false until the next change.
    public mutating func saveAndRebase(to url: URL) throws {
        let written = try buildArchiveForSave()
        try written.write(to: url)
        archive = written
        initialArchive = written
        initialHome = home
        initialAppMeta = appMeta
    }

    public func save(to url: URL) throws {
        try buildArchiveForSave().write(to: url)
    }

    private func buildArchiveForSave() throws -> Sh3dArchive {
        guard isModified else {
            return archive
        }
        var out = archive
        out["Home.xml"] = XMLCodec.serialize(home)
        out["Home"] = nil
        out[Self.appMetaEntry] = appMeta

        let digests = buildContentDigests(in: out)
        out["ContentDigests"] = digests
        return out
    }

    private func buildContentDigests(in outArchive: Sh3dArchive) -> Data? {
        let excluded: Set<String> = ["Home", "Home.xml", "ContentDigests", Self.appMetaEntry]
        let contentEntries = outArchive.entries.filter { entry in
            !entry.path.hasSuffix("/") && !excluded.contains(entry.path)
        }
        guard !contentEntries.isEmpty else {
            return nil
        }

        let referencedPaths = collectReferencedContentPaths(in: home.root)
        var text = "ContentDigests-Version: 1.0\n\n"
        var processedUnits = Set<String>()

        for entry in contentEntries {
            if let slash = entry.path.firstIndex(of: "/") {
                let topDir = String(entry.path[...slash]) // includes trailing "/"
                guard processedUnits.insert(topDir).inserted else { continue }

                let siblings = contentEntries
                    .filter { $0.path.hasPrefix(topDir) && Self.isSignificantDigestEntry($0.path) }
                    .sorted { $0.path < $1.path }

                var combined = Data()
                for sibling in siblings {
                    combined.append(sibling.data)
                }
                let digestB64 = Data(sha1(combined)).base64EncodedString()

                let refsInDir = Set(referencedPaths.filter { $0.hasPrefix(topDir) })
                let unitName = (refsInDir.count == 1) ? refsInDir.first! : topDir
                text += "Name: \(unitName)\nSHA-1-Digest: \(digestB64)\n\n"
            } else {
                guard processedUnits.insert(entry.path).inserted else { continue }
                let digestB64 = Data(sha1(entry.data)).base64EncodedString()
                text += "Name: \(entry.path)\nSHA-1-Digest: \(digestB64)\n\n"
            }
        }

        return Data(text.utf8)
    }

    private static func isSignificantDigestEntry(_ path: String) -> Bool {
        let upper = path.uppercased()
        return upper != "LICENSE.TXT" && !upper.hasSuffix("/LICENSE.TXT")
    }

    private func collectReferencedContentPaths(in element: XElement) -> [String] {
        let refAttrs: Set<String> = ["model", "icon", "planIcon", "texture", "image"]
        var result: [String] = []
        for attr in element.attributes where refAttrs.contains(attr.name) {
            result.append(attr.value)
        }
        for child in element.childElements {
            result.append(contentsOf: collectReferencedContentPaths(in: child))
        }
        return result
    }
}

/// Linear undo/redo over whole states (XDocument is a value type: snapshots are cheap and always correct).
public struct UndoHistory<State: Equatable & Sendable>: Sendable {
    public private(set) var current: State
    public let limit: Int

    private struct Entry: Sendable {
        var state: State
        var label: String
    }

    private var undoStack: [Entry] = []
    private var redoStack: [Entry] = []

    public init(_ initial: State, limit: Int = 200) {
        self.current = initial
        self.limit = max(0, limit)
    }

    /// Records a new state. Ignored if equal to current. Clears redo. Drops the oldest beyond `limit`.
    /// Replaces the current state without touching undo/redo (used after a save rebases the document).
    public mutating func replaceCurrent(_ state: State) {
        current = state
    }

    public mutating func push(_ state: State, label: String) {
        guard state != current else { return }
        redoStack.removeAll()
        guard limit > 0 else {
            current = state
            return
        }
        undoStack.append(Entry(state: current, label: label))
        if undoStack.count > limit {
            undoStack.removeFirst(undoStack.count - limit)
        }
        current = state
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var undoLabel: String? { undoStack.last?.label }   // label of the change that undo() would revert
    public var redoLabel: String? { redoStack.last?.label }

    @discardableResult public mutating func undo() -> Bool {
        guard let entry = undoStack.popLast() else { return false }
        redoStack.append(Entry(state: current, label: entry.label))
        current = entry.state
        return true
    }

    @discardableResult public mutating func redo() -> Bool {
        guard let entry = redoStack.popLast() else { return false }
        undoStack.append(Entry(state: current, label: entry.label))
        current = entry.state
        return true
    }
}
