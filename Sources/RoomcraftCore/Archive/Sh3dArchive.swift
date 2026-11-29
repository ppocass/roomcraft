import Foundation

/// One file inside a .sh3d (ZIP) archive. Directory entries keep their trailing "/" and empty data.
public struct ArchiveEntry: Equatable, Sendable {
    public var path: String
    public var data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }
}

public enum ArchiveError: Error, Equatable {
    case notAZip
    case corruptEntry(String)
    case duplicateEntry(String)
}

/// Lossless in-memory view of a ZIP archive: every entry, in original order, with its uncompressed bytes.
/// Contract: read(data: write()) returns the same entries (paths, order, bytes).
public struct Sh3dArchive: Equatable, Sendable {
    public var entries: [ArchiveEntry]

    public init(entries: [ArchiveEntry] = []) {
        self.entries = entries
    }

    /// Reads a ZIP from memory. Throws ArchiveError.notAZip if the bytes are not a ZIP,
    /// ArchiveError.duplicateEntry if two entries share a path.
    public static func read(data: Data) throws -> Sh3dArchive {
        fatalError("TODO: Sh3dArchive.read(data:)")
    }

    public static func read(from url: URL) throws -> Sh3dArchive {
        try read(data: Data(contentsOf: url))
    }

    /// Serializes to ZIP bytes (deflate for non-empty files, entries in `entries` order).
    public func data() throws -> Data {
        fatalError("TODO: Sh3dArchive.data()")
    }

    /// Atomic write (temp file in the same directory, then rename).
    public func write(to url: URL) throws {
        fatalError("TODO: Sh3dArchive.write(to:)")
    }

    public var paths: [String] { entries.map(\.path) }

    /// get: bytes of the entry or nil. set: replaces in place (keeps position),
    /// appends at the end if new, removes if nil.
    public subscript(path: String) -> Data? {
        get { entries.first(where: { $0.path == path })?.data }
        set {
            if let i = entries.firstIndex(where: { $0.path == path }) {
                if let newValue { entries[i].data = newValue } else { entries.remove(at: i) }
            } else if let newValue {
                entries.append(ArchiveEntry(path: path, data: newValue))
            }
        }
    }
}
