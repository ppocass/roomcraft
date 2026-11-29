#if os(macOS)
import AppKit
import Combine
import Foundation
import RoomcraftCore
import SwiftUI
import UniformTypeIdentifiers

/// Central @MainActor coordinator for document opening, saving, recent files,
/// window tracking, and active document menu state.
@MainActor
final class AppCoordinator: ObservableObject {
    static let shared = AppCoordinator()

    private static let recentDefaultsKey = "recentPlans"
    private static let maxRecents = 10

    @Published private(set) var recentURLs: [URL] = []
    @Published var alertError: String?

    // Mirrored active-document state so SwiftUI `.commands` reliably refreshes on edits and window switches.
    @Published private(set) var hasActiveStore = false
    @Published private(set) var activeCanUndo = false
    @Published private(set) var activeCanRedo = false
    @Published private(set) var activeUndoLabel: String?
    @Published private(set) var activeRedoLabel: String?

    private struct TrackedWindow {
        let storeId: UUID
        let kind: RoomcraftWindowKind
        weak var window: NSWindow?
    }

    private var trackedWindows: [ObjectIdentifier: TrackedWindow] = [:]
    private var openWindowHandler: ((RoomcraftWindowKind, WindowTarget) -> Void)?
    private var pendingOpens: [(RoomcraftWindowKind, WindowTarget)] = []
    private var windowWaiters: [WindowWaitKey: [CheckedContinuation<NSWindow, Never>]] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private var activeStoreCancellable: AnyCancellable?

    private struct WindowWaitKey: Hashable {
        let storeId: UUID
        let kind: RoomcraftWindowKind
    }

    private init() {
        loadRecents()
        observeActiveStore()
    }

    // MARK: - Active Store Observation

    private func observeActiveStore() {
        let registry = StoreRegistry.shared
        Publishers.CombineLatest(registry.$activeStoreId, registry.$stores)
            .sink { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.bindActiveStore(StoreRegistry.shared.activeStore)
                }
            }
            .store(in: &cancellables)
        bindActiveStore(registry.activeStore)
    }

    private func bindActiveStore(_ store: HomeStore?) {
        activeStoreCancellable?.cancel()
        activeStoreCancellable = nil
        syncMenuState(from: store)
        guard let store else { return }
        activeStoreCancellable = store.$revision
            .sink { [weak self, weak store] _ in
                Task { @MainActor [weak self, weak store] in
                    self?.syncMenuState(from: store)
                }
            }
    }

    private func syncMenuState(from store: HomeStore?) {
        hasActiveStore = store != nil
        activeCanUndo = store?.canUndo ?? false
        activeCanRedo = store?.canRedo ?? false
        activeUndoLabel = store?.undoLabel
        activeRedoLabel = store?.redoLabel
    }

    // MARK: - Window Management

    func registerOpenWindow(_ handler: @escaping (RoomcraftWindowKind, WindowTarget) -> Void) {
        openWindowHandler = handler
        if !pendingOpens.isEmpty {
            let queued = pendingOpens
            pendingOpens.removeAll()
            for (kind, target) in queued {
                handler(kind, target)
            }
        }
    }

    func openWindow(kind: RoomcraftWindowKind, target: WindowTarget) {
        if let handler = openWindowHandler {
            handler(kind, target)
        } else {
            pendingOpens.append((kind, target))
        }
    }

    func registerWindow(_ window: NSWindow, storeId: UUID, kind: RoomcraftWindowKind) {
        pruneDeadWindows()
        let key = ObjectIdentifier(window)
        trackedWindows[key] = TrackedWindow(storeId: storeId, kind: kind, window: window)

        let waitKey = WindowWaitKey(storeId: storeId, kind: kind)
        if let continuations = windowWaiters.removeValue(forKey: waitKey) {
            for continuation in continuations {
                continuation.resume(returning: window)
            }
        }
    }

    func unregisterWindow(_ window: NSWindow) {
        trackedWindows.removeValue(forKey: ObjectIdentifier(window))
        pruneDeadWindows()
    }

    func window(for storeId: UUID, kind: RoomcraftWindowKind) -> NSWindow? {
        pruneDeadWindows()
        return trackedWindows.values.first { $0.storeId == storeId && $0.kind == kind }?.window
    }

    func waitForWindow(storeId: UUID, kind: RoomcraftWindowKind) async -> NSWindow {
        if let existing = window(for: storeId, kind: kind) {
            return existing
        }
        return await withCheckedContinuation { continuation in
            let key = WindowWaitKey(storeId: storeId, kind: kind)
            windowWaiters[key, default: []].append(continuation)
        }
    }

    private func pruneDeadWindows() {
        trackedWindows = trackedWindows.filter { $0.value.window != nil }
    }

    // MARK: - Recent Files

    private func loadRecents() {
        let paths = UserDefaults.standard.stringArray(forKey: Self.recentDefaultsKey) ?? []
        recentURLs = paths.map { URL(fileURLWithPath: $0) }
    }

    func recordRecent(_ url: URL) {
        let standardized = url.standardizedFileURL
        var paths = recentURLs.map { $0.standardizedFileURL.path }
        paths.removeAll { $0 == standardized.path }
        paths.insert(standardized.path, at: 0)
        if paths.count > Self.maxRecents {
            paths = Array(paths.prefix(Self.maxRecents))
        }
        UserDefaults.standard.set(paths, forKey: Self.recentDefaultsKey)
        recentURLs = paths.map { URL(fileURLWithPath: $0) }
    }

    // MARK: - Open / Save / Close

    @discardableResult
    func openPlan(url: URL, kind: RoomcraftWindowKind = .plan) async throws -> HomeStore {
        let store = try await StoreRegistry.shared.open(url: url)
        recordRecent(url)
        openWindow(kind: kind, target: WindowTarget(storeId: store.id))
        return store
    }

    func openPlanSafely(url: URL, kind: RoomcraftWindowKind = .plan) {
        Task {
            do {
                _ = try await openPlan(url: url, kind: kind)
            } catch {
                self.alertError = "Impossible d'ouvrir « \(url.lastPathComponent) » : \(error.localizedDescription)"
            }
        }
    }

    struct MCPOpenResult: Sendable {
        let path: String
        let walls: Int
        let furniture: Int
    }

    func openPlanFromMCP(path: String) async throws -> MCPOpenResult {
        let url = URL(fileURLWithPath: path)
        let store = try await openPlan(url: url, kind: .plan)
        return MCPOpenResult(
            path: url.standardizedFileURL.path,
            walls: store.snapshot.walls.count,
            furniture: store.snapshot.pieces.count
        )
    }

    func openFileWithPanel() {
        let panel = NSOpenPanel()
        panel.title = "Ouvrir un plan"
        panel.prompt = "Ouvrir"
        panel.allowedContentTypes = [UTType(filenameExtension: "sh3d") ?? .data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        if panel.runModal() == .OK, let url = panel.url {
            openPlanSafely(url: url)
        }
    }

    @discardableResult
    func saveStore(_ store: HomeStore) async -> Bool {
        if store.url == nil {
            return await saveStoreAs(store)
        }
        await store.save()
        if let url = store.url {
            recordRecent(url)
        }
        return store.lastError == nil
    }

    @discardableResult
    func saveStoreAs(_ store: HomeStore) async -> Bool {
        let panel = NSSavePanel()
        panel.title = "Enregistrer sous"
        panel.prompt = "Enregistrer"
        panel.allowedContentTypes = [UTType(filenameExtension: "sh3d") ?? .data]
        panel.nameFieldStringValue = "\(store.displayName).sh3d"
        if let existingDir = store.url?.deletingLastPathComponent() {
            panel.directoryURL = existingDir
        }
        guard panel.runModal() == .OK, let targetURL = panel.url else {
            return false
        }
        await store.save(to: targetURL)
        if let url = store.url {
            recordRecent(url)
        }
        return store.lastError == nil
    }

    func saveActiveDocument() async {
        guard let store = StoreRegistry.shared.activeStore else { return }
        _ = await saveStore(store)
    }

    func saveActiveDocumentAs() async {
        guard let store = StoreRegistry.shared.activeStore else { return }
        _ = await saveStoreAs(store)
    }

    func closeActiveDocument() {
        guard let store = StoreRegistry.shared.activeStore else { return }
        if store.isModified {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Voulez-vous enregistrer les modifications apportées à « \(store.displayName) » ?"
            alert.informativeText = "Vos modifications seront perdues si vous ne les enregistrez pas."
            alert.addButton(withTitle: "Enregistrer")
            alert.addButton(withTitle: "Ne pas enregistrer")
            alert.addButton(withTitle: "Annuler")
            let response = alert.runModal()
            switch response {
            case .alertFirstButtonReturn:
                Task {
                    let saved = await self.saveStore(store)
                    if saved {
                        self.finishClosingStore(store.id)
                    }
                }
                return
            case .alertSecondButtonReturn:
                break
            default:
                return
            }
        }
        finishClosingStore(store.id)
    }

    private func finishClosingStore(_ storeId: UUID) {
        pruneDeadWindows()
        let windowsToClose = trackedWindows.values
            .filter { $0.storeId == storeId }
            .compactMap { $0.window }
        for window in windowsToClose {
            window.close()
        }
        StoreRegistry.shared.close(storeId)
    }
}
#endif
