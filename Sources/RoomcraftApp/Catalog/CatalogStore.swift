#if os(macOS)
import AppKit
import CryptoKit
import SwiftUI
import RoomcraftCore

/// The furniture catalog of the app: index + icons shipped in Roomcraft.app (Resources/Catalog, made by
/// tools/catalog-build), pieces downloaded on demand from the GitHub releases of the project into
/// ~/Library/Application Support/Roomcraft/Catalog. Shared by every window.
@MainActor
final class CatalogStore: ObservableObject {
    static let shared = CatalogStore()

    enum PieceState: Equatable {
        case available        // in the app or already downloaded
        case remote           // to download
        case downloading
        case failed(String)
    }

    @Published private(set) var index: CatalogIndex?
    @Published private(set) var loadError: String?
    @Published private(set) var localIds: Set<String> = []
    @Published private(set) var downloading: Set<String> = []
    @Published private(set) var failures: [String: String] = [:]
    @Published private(set) var favorites: Set<String>
    @Published private(set) var recents: [String]
    /// Bulk download of a library: key -> (done, total).
    @Published private(set) var bulkProgress: [String: (done: Int, total: Int)] = [:]
    @Published private(set) var isInstallingBase = false

    private(set) var searchIndex = CatalogSearchIndex([])
    private(set) var piecesById: [String: CatalogPiece] = [:]
    private var iconCache = NSCache<NSString, NSImage>()
    private var bulkCancelled: Set<String> = []

    private static let favoritesKey = "catalog.favorites"
    private static let recentsKey = "catalog.recents"
    static let baseURL = URL(string: "https://github.com/ppocass/roomcraft/releases/download/catalog-base/catalog-base.zip")!

    private init() {
        favorites = Set(UserDefaults.standard.stringArray(forKey: Self.favoritesKey) ?? [])
        recents = UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
        iconCache.countLimit = 2000
        load()
    }

    // MARK: - Locations

    /// Catalog shipped in the app; ROOMCRAFT_CATALOG_DIR overrides it (development), and a catalog-base downloaded
    /// by the app itself is used when the app was built without one.
    private var bundledDir: URL? {
        if let env = ProcessInfo.processInfo.environment["ROOMCRAFT_CATALOG_DIR"], !env.isEmpty {
            return URL(fileURLWithPath: env)
        }
        if let res = Bundle.main.resourceURL?.appendingPathComponent("Catalog"),
           FileManager.default.fileExists(atPath: res.appendingPathComponent("index.json").path) {
            return res
        }
        let installed = supportDir.appendingPathComponent("base")
        if FileManager.default.fileExists(atPath: installed.appendingPathComponent("index.json").path) {
            return installed
        }
        return nil
    }

    private var supportDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Roomcraft/Catalog")
    }

    private func downloadedURL(_ piece: CatalogPiece) -> URL {
        supportDir.appendingPathComponent("packages/\(piece.library)/\(piece.asset).zip")
    }

    private func bundledPackageURL(_ piece: CatalogPiece) -> URL? {
        bundledDir?.appendingPathComponent("packages/\(piece.library)/\(piece.asset).zip")
    }

    private func packageURL(_ piece: CatalogPiece) -> URL? {
        if piece.bundled, let url = bundledPackageURL(piece), FileManager.default.fileExists(atPath: url.path) {
            return url
        }
        let url = downloadedURL(piece)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    // MARK: - Loading

    func load() {
        guard let dir = bundledDir else {
            index = nil
            loadError = "Le catalogue de meubles n'est pas installé dans cette version de Roomcraft."
            return
        }
        do {
            let decoded = try CatalogIndex.decode(Data(contentsOf: dir.appendingPathComponent("index.json")))
            index = decoded
            loadError = nil
            searchIndex = CatalogSearchIndex(decoded.pieces)
            piecesById = Dictionary(decoded.pieces.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            refreshLocal()
        } catch {
            index = nil
            loadError = "Catalogue illisible : \(error.localizedDescription)"
        }
    }

    private func refreshLocal() {
        guard let index else { return }
        localIds = Set(index.pieces.filter { packageURL($0) != nil }.map(\.id))
    }

    /// Downloads catalog-base.zip (index + icons + base pieces) when the app was built without the catalog.
    func installBase() async {
        guard !isInstallingBase else { return }
        isInstallingBase = true
        defer { isInstallingBase = false }
        do {
            let (data, response) = try await URLSession.shared.data(from: Self.baseURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                throw CatalogError.badPackage("téléchargement refusé")
            }
            let archive = try Sh3dArchive.read(data: data)
            let target = supportDir.appendingPathComponent("base")
            try? FileManager.default.removeItem(at: target)
            for entry in archive.entries where !entry.path.hasSuffix("/") {
                guard !entry.path.contains("..") else { continue }
                let url = target.appendingPathComponent(entry.path)
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try entry.data.write(to: url, options: .atomic)
            }
            load()
        } catch {
            loadError = "Téléchargement du catalogue impossible : \(error.localizedDescription)"
        }
    }

    // MARK: - Queries

    var pieces: [CatalogPiece] { index?.pieces ?? [] }
    var libraries: [CatalogLibrary] { index?.libraries ?? [] }

    func piece(_ id: String) -> CatalogPiece? { piecesById[id] }

    func state(of piece: CatalogPiece) -> PieceState {
        if localIds.contains(piece.id) { return .available }
        if downloading.contains(piece.id) { return .downloading }
        if let failure = failures[piece.id] { return .failed(failure) }
        return .remote
    }

    func isLocal(_ piece: CatalogPiece) -> Bool { localIds.contains(piece.id) }

    func icon(for piece: CatalogPiece) -> NSImage? {
        let key = piece.id as NSString
        if let cached = iconCache.object(forKey: key) { return cached }
        guard let dir = bundledDir else { return nil }
        let url = dir.appendingPathComponent("icons/\(piece.library)/\(piece.asset).webp")
        guard let image = NSImage(contentsOf: url) else { return nil }
        iconCache.setObject(image, forKey: key)
        return image
    }

    func localCount(library key: String) -> Int {
        pieces.filter { $0.library == key && localIds.contains($0.id) }.count
    }

    func licenseText() -> String? {
        guard let dir = bundledDir?.appendingPathComponent("licenses"),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return nil }
        return files.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n\n")
    }

    // MARK: - Favorites, recents

    func toggleFavorite(_ piece: CatalogPiece) {
        if favorites.contains(piece.id) { favorites.remove(piece.id) } else { favorites.insert(piece.id) }
        UserDefaults.standard.set(Array(favorites).sorted(), forKey: Self.favoritesKey)
    }

    private func noteRecent(_ piece: CatalogPiece) {
        recents.removeAll { $0 == piece.id }
        recents.insert(piece.id, at: 0)
        if recents.count > 24 { recents.removeLast(recents.count - 24) }
        UserDefaults.standard.set(recents, forKey: Self.recentsKey)
    }

    // MARK: - Download

    /// Downloads the package of a piece (no-op when it is already on the Mac). Returns false on failure.
    @discardableResult
    func download(_ piece: CatalogPiece) async -> Bool {
        if localIds.contains(piece.id) { return true }
        if downloading.contains(piece.id) {
            while downloading.contains(piece.id) {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            return localIds.contains(piece.id)
        }
        guard let raw = piece.url, let url = URL(string: raw) else {
            failures[piece.id] = "pas d'adresse de téléchargement"
            return false
        }
        downloading.insert(piece.id)
        failures[piece.id] = nil
        defer { downloading.remove(piece.id) }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw CatalogError.badPackage("le serveur a répondu \((response as? HTTPURLResponse)?.statusCode ?? 0)")
            }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard digest == piece.sha256 else {
                throw CatalogError.badPackage("fichier abîmé pendant le téléchargement")
            }
            let target = downloadedURL(piece)
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: target, options: .atomic)
            localIds.insert(piece.id)
            return true
        } catch {
            failures[piece.id] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    /// Downloads every piece of a library, 4 at a time.
    func downloadLibrary(_ key: String) async {
        let todo = pieces.filter { $0.library == key && !localIds.contains($0.id) }
        guard !todo.isEmpty, bulkProgress[key] == nil else { return }
        bulkCancelled.remove(key)
        bulkProgress[key] = (0, todo.count)
        var done = 0
        while done < todo.count, !bulkCancelled.contains(key) {
            let chunk = Array(todo[done..<min(done + 4, todo.count)])
            await withTaskGroup(of: Void.self) { group in
                for piece in chunk {
                    group.addTask { @MainActor in _ = await self.download(piece) }
                }
            }
            done += chunk.count
            bulkProgress[key] = (done, todo.count)
        }
        bulkProgress[key] = nil
    }

    func cancelLibraryDownload(_ key: String) {
        bulkCancelled.insert(key)
    }

    func removeDownload(_ piece: CatalogPiece) {
        guard !piece.bundled else { return }
        try? FileManager.default.removeItem(at: downloadedURL(piece))
        localIds.remove(piece.id)
    }

    func removeLibrary(_ key: String) {
        try? FileManager.default.removeItem(at: supportDir.appendingPathComponent("packages/\(key)"))
        refreshLocal()
    }

    // MARK: - Placement

    /// Adds a piece to the plan (downloads it first when needed) and selects it.
    /// angle in radians, depth overrides the catalog depth (door fitted to a wall).
    func place(_ piece: CatalogPiece, in store: HomeStore, x: Double, y: Double, angle: Double = 0,
               depth: Double? = nil, level: String?) async {
        guard await download(piece) else {
            store.lastError = "Téléchargement de « \(piece.name.fr) » : \(failures[piece.id] ?? "échec")"
            return
        }
        guard let url = packageURL(piece) else { return }
        do {
            let package = try CatalogPackage.read(Data(contentsOf: url))
            let newId = try await store.applyDocumentResult("Ajouter \(piece.name.fr)") { doc in
                try doc.placeCatalogPiece(piece, package: package, x: x, y: y, angle: angle, depth: depth,
                                          level: level)
            }
            store.selection = [newId]
            noteRecent(piece)
        } catch {
            store.lastError = "Ajouter « \(piece.name.fr) » : \((error as? LocalizedError)?.errorDescription ?? "\(error)")"
        }
    }
}

extension CatalogPiece {
    var dimensionsText: String {
        func f(_ v: Double) -> String {
            v.rounded() == v ? String(Int(v)) : String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
        }
        return "\(f(width)) × \(f(depth)) × \(f(height)) cm"
    }

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
    }
}

/// Text put on the drag pasteboard when a piece is dragged from the catalog to the plan.
enum CatalogDrag {
    static let prefix = "roomcraft-catalog:"
    static func payload(_ piece: CatalogPiece) -> String { prefix + piece.id }
    static func pieceId(from text: String) -> String? {
        text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : nil
    }
}
#endif
