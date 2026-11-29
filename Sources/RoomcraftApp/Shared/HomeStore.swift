#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

/// The four kinds of windows a document can show at the same time.
enum RoomcraftWindowKind: String, CaseIterable, Codable, Hashable, Sendable {
    case plan, orbit, walk, furniture

    var title: String {
        switch self {
        case .plan: return "Plan 2D"
        case .orbit: return "Vue 3D"
        case .walk: return "Promenade"
        case .furniture: return "Éditeur de meuble"
        }
    }
}

/// Value passed to openWindow(id: kind.rawValue, value: target).
struct WindowTarget: Codable, Hashable, Sendable {
    var storeId: UUID
    var pieceId: String? = nil
}

/// Main-thread mirror of one HomeSession. Every window of the same document observes the same store:
/// same snapshot, same selection, same undo stack. Edits from windows AND from the MCP server go through the
/// session, and `refresh()` runs after each change, so all windows update live.
@MainActor
final class HomeStore: ObservableObject, Identifiable {
    let id = UUID()
    let session: HomeSession

    @Published private(set) var url: URL?
    @Published private(set) var document: Sh3dDocument
    @Published private(set) var snapshot: HomeSnapshot
    @Published private(set) var revision = 0
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false
    @Published private(set) var undoLabel: String?
    @Published private(set) var redoLabel: String?
    @Published private(set) var isModified = false
    /// Element ids (Home.xml id attribute) selected in any window.
    @Published var selection: Set<String> = []
    /// Set by another window (e.g. 3D context menu "Modifier...") to ask the Plan window to open the edit sheet of this
    /// element id; the Plan window opens it (bringing itself forward) and sets it back to nil.
    @Published var editRequest: String?
    /// Last error to show to the user (alert), cleared by the UI.
    @Published var lastError: String?

    /// Windows register a way to render themselves to an image (used by --snapshot mode).
    var snapshotProviders: [RoomcraftWindowKind: () -> NSImage?] = [:]

    private var listenTask: Task<Void, Never>?

    var displayName: String { url?.deletingPathExtension().lastPathComponent ?? "Sans titre" }

    init(session: HomeSession, document: Sh3dDocument, snapshot: HomeSnapshot, url: URL?) {
        self.session = session
        self.document = document
        self.snapshot = snapshot
        self.url = url
        listen()
    }

    static func open(url: URL) async throws -> HomeStore {
        let session = try HomeSession.open(url: url)
        let document = await session.document
        let snapshot = try await session.snapshot()
        return HomeStore(session: session, document: document, snapshot: snapshot, url: url)
    }

    deinit { listenTask?.cancel() }

    private func listen() {
        let session = self.session
        listenTask = Task { [weak self] in
            let stream = await session.changes()
            for await _ in stream {
                guard let self else { return }
                await self.refresh()
            }
        }
    }

    /// Pulls the current state from the session.
    func refresh() async {
        let doc = await session.document
        document = doc
        if let snap = try? await session.snapshot() { snapshot = snap }
        canUndo = await session.canUndo
        canRedo = await session.canRedo
        undoLabel = await session.undoLabel
        redoLabel = await session.redoLabel
        url = await session.url
        isModified = doc.isModified
        let live = Set(snapshot.walls.map(\.id) + snapshot.rooms.map(\.id) + snapshot.pieces.map(\.id)
                       + snapshot.pieces.flatMap(\.groupPath)
                       + snapshot.labels.map(\.id) + snapshot.dimensionLines.map(\.id))
        selection = selection.intersection(live)
        revision += 1
    }

    /// Edits Home.xml through the session (undoable). Errors go to lastError.
    func apply(_ label: String, _ change: @escaping @Sendable (inout XDocument) throws -> Void) {
        let session = self.session
        Task {
            do { try await session.apply(label, change) } catch { self.lastError = "\(label) : \(error)" }
        }
    }

    /// Edits the whole document (archive content + app-meta), e.g. furniture bakes.
    func applyDocument(_ label: String, _ change: @escaping @Sendable (inout Sh3dDocument) throws -> Void) {
        let session = self.session
        Task {
            do { try await session.applyDocument(label, change) } catch { self.lastError = "\(label) : \(error)" }
        }
    }

    func undo() { let s = session; Task { await s.undo() } }
    func redo() { let s = session; Task { await s.redo() } }

    func save(to url: URL? = nil) async {
        do {
            try await session.save(to: url)
            await refresh()
        } catch {
            lastError = "Enregistrement : \(error)"
        }
    }
}

/// All open documents. One store per file; opening the same file twice returns the same store.
@MainActor
final class StoreRegistry: ObservableObject {
    static let shared = StoreRegistry()

    @Published private(set) var stores: [UUID: HomeStore] = [:]
    /// Store of the most recently focused window (target of menu commands and of the MCP server).
    @Published var activeStoreId: UUID?

    var activeStore: HomeStore? { activeStoreId.flatMap { stores[$0] } ?? stores.values.first }

    func store(_ id: UUID) -> HomeStore? { stores[id] }

    func open(url: URL) async throws -> HomeStore {
        let standardized = url.standardizedFileURL
        if let existing = stores.values.first(where: { $0.url?.standardizedFileURL == standardized }) {
            activeStoreId = existing.id
            return existing
        }
        let store = try await HomeStore.open(url: standardized)
        stores[store.id] = store
        activeStoreId = store.id
        return store
    }

    func close(_ id: UUID) {
        stores[id] = nil
        if activeStoreId == id { activeStoreId = stores.keys.first }
    }
}
#endif
