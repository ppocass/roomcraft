import Foundation
#if canImport(Glibc)
import Glibc
#endif
import ZIPFoundation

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
        let archive: Archive
        do {
            archive = try Archive(data: data, accessMode: .read)
        } catch {
            throw ArchiveError.notAZip
        }

        var entries: [ArchiveEntry] = []
        var seen = Set<String>()

        for entry in archive {
            let path = entry.path
            if seen.contains(path) {
                throw ArchiveError.duplicateEntry(path)
            }
            seen.insert(path)

            switch entry.type {
            case .directory:
                entries.append(ArchiveEntry(path: path, data: Data()))
            case .file, .symlink:
                var fileData = Data()
                do {
                    _ = try archive.extract(entry) { chunk in
                        fileData.append(chunk)
                    }
                } catch {
                    throw ArchiveError.corruptEntry(path)
                }
                entries.append(ArchiveEntry(path: path, data: fileData))
            }
        }

        return Sh3dArchive(entries: entries)
    }

    public static func read(from url: URL) throws -> Sh3dArchive {
        try read(data: Data(contentsOf: url))
    }

    /// Serializes to ZIP bytes (deflate for non-empty files, entries in `entries` order).
    public func data() throws -> Data {
        let archive = try Archive(accessMode: .create)
        var seen = Set<String>()

        for entry in entries {
            if seen.contains(entry.path) {
                throw ArchiveError.duplicateEntry(entry.path)
            }
            seen.insert(entry.path)

            if entry.path.hasSuffix("/") {
                try archive.addEntry(with: entry.path, type: .directory, uncompressedSize: Int64(0)) { (_: Int64, _: Int) in
                    Data()
                }
            } else {
                let entryData = entry.data
                let method: CompressionMethod = entryData.isEmpty ? .none : .deflate
                try archive.addEntry(
                    with: entry.path,
                    type: .file,
                    uncompressedSize: Int64(entryData.count),
                    compressionMethod: method
                ) { position, size in
                    let offset = Int(position)
                    let start = entryData.index(entryData.startIndex, offsetBy: offset)
                    let length = min(size, entryData.count - offset)
                    let end = entryData.index(start, offsetBy: length)
                    return entryData[start..<end]
                }
            }
        }

        return archive.data ?? Data()
    }

    /// Atomic write (temp file in the same directory, then rename).
    public func write(to url: URL) throws {
        let zipData = try data()
        let directory = url.deletingLastPathComponent()
        let tempURL = directory.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: tempURL)
        }
        try zipData.write(to: tempURL, options: [])
        if FileManager.default.fileExists(atPath: url.path) {
            #if os(Linux)
            if rename(tempURL.path, url.path) != 0 {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            #else
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tempURL)
            #endif
        } else {
            try FileManager.default.moveItem(at: tempURL, to: url)
        }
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
