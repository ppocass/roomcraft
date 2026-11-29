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
    @Published private(set) var hasKeyWindow = false
    @Published private(set) var isEditingText = false

    private struct TrackedWindow {
        let storeId: UUID
        let kind: RoomcraftWindowKind
        weak var window: NSWindow?
    }

    private var trackedWindows: [ObjectIdentifier: TrackedWindow] = [:]
    private var untitledTempDirs: [UUID: URL] = [:]
    /// Documents whose windows may close (or whose store may be released) without asking to save again.
    private var discardingStoreIds: Set<UUID> = []
    /// Documents whose unsaved-changes alert is currently shown; stops a second alert from piling up.
    private var closingStoreIds: Set<UUID> = []
    private var openWindowHandler: ((RoomcraftWindowKind, WindowTarget) -> Void)?
    private var pendingOpens: [(RoomcraftWindowKind, WindowTarget)] = []
    private var windowWaiters: [WindowWaitKey: [CheckedContinuation<NSWindow, Never>]] = [:]
    private var cancellables: Set<AnyCancellable> = []
    private var activeStoreCancellable: AnyCancellable?
    private var windowObservers: [NSObjectProtocol] = []
    private var responderMonitor: Any?

    private struct WindowWaitKey: Hashable {
        let storeId: UUID
        let kind: RoomcraftWindowKind
    }

    private init() {
        loadRecents()
        observeActiveStore()
        observeWindowAndResponderState()
    }

    // MARK: - Active Store & Responder Observation

    private func observeWindowAndResponderState() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didResignKeyNotification,
            NSWindow.willCloseNotification,
            // Sent after the window updated its first responder: a text field that took or lost the focus is
            // seen right away, without waiting for the next keystroke.
            NSWindow.didUpdateNotification
        ]
        for name in names {
            windowObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshWindowAndResponderState()
                }
            })
        }
        if !SnapshotRunner.isEnabled {
            responderMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
                Task { @MainActor [weak self] in
                    self?.refreshWindowAndResponderState()
                }
                return event
            }
        }
        refreshWindowAndResponderState()
    }

    func refreshWindowAndResponderState() {
        let keyWin = NSApp?.keyWindow
        let nextHasKey = keyWin != nil
        let nextEditingText = isTextEditing(in: keyWin)
        if hasKeyWindow != nextHasKey {
            hasKeyWindow = nextHasKey
        }
        if isEditingText != nextEditingText {
            isEditingText = nextEditingText
        }
    }

    /// A text field has the focus: NSTextView (TextField/TextEditor), NSTextField, or a text view inside a view
    /// based SwiftUI control (TextField in a form or a search field).
    private func isTextEditing(in window: NSWindow?) -> Bool {
        guard let responder = window?.firstResponder as? NSResponder else { return false }
        if responder is NSText { return true }
        if let editor = window?.fieldEditor(false, for: nil), responder === editor { return true }
        if let control = responder as? NSControl, control.currentEditor() != nil { return true }
        return false
    }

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
        let removed = trackedWindows.removeValue(forKey: ObjectIdentifier(window))
        pruneDeadWindows()
        if !SnapshotRunner.isEnabled, let storeId = removed?.storeId {
            let stillHasWindow = trackedWindows.values.contains { $0.storeId == storeId && $0.window != nil }
            if !stillHasWindow, let store = StoreRegistry.shared.store(storeId) {
                if store.isModified && discardingStoreIds.remove(storeId) == nil {
                    // Last window of a modified document: same alert as Maj-Cmd-W.
                    closeStoreWithConfirmation(store)
                } else {
                    StoreRegistry.shared.close(storeId)
                    cleanupStoreTracking(storeId)
                }
            }
        }
        refreshWindowAndResponderState()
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

    func clearRecents() {
        UserDefaults.standard.removeObject(forKey: Self.recentDefaultsKey)
        recentURLs = []
    }

    // MARK: - New / Open / Save / Close

    func isUntitled(_ storeId: UUID) -> Bool {
        untitledTempDirs[storeId] != nil
    }

    func newPlan(kind: RoomcraftWindowKind = .plan) {
        Task {
            await createAndOpenNewPlan(kind: kind)
        }
    }

    @discardableResult
    private func createAndOpenNewPlan(kind: RoomcraftWindowKind) async -> HomeStore? {
        let dirURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("roomcraft-new-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let fileURL = dirURL.appendingPathComponent("Sans titre.sh3d")
            let root = XElement(
                name: "home",
                attributes: [
                    XAttribute("version", "7400"),
                    XAttribute("name", "Sans titre"),
                    XAttribute("wallHeight", sh3dNumber(AppPreferences.shared.newWallHeight)),
                ]
            )
            let home = XDocument(declaration: "<?xml version='1.0'?>", root: root)
            let archive = Sh3dArchive(entries: [ArchiveEntry(path: "Home.xml", data: XMLCodec.serialize(home))])
            try archive.write(to: fileURL)

            let store = try await StoreRegistry.shared.open(url: fileURL)
            untitledTempDirs[store.id] = dirURL
            openWindow(kind: kind, target: WindowTarget(storeId: store.id))
            return store
        } catch {
            try? FileManager.default.removeItem(at: dirURL)
            alertError = "Impossible de créer un nouveau plan : \(error.localizedDescription)"
            return nil
        }
    }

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
        if store.url == nil || isUntitled(store.id) {
            return await saveStoreAs(store)
        }
        await store.save()
        guard store.lastError == nil else {
            return false
        }
        if let url = store.url {
            recordRecent(url)
        }
        return true
    }

    @discardableResult
    func saveStoreAs(_ store: HomeStore) async -> Bool {
        let panel = NSSavePanel()
        panel.title = "Enregistrer sous"
        panel.prompt = "Enregistrer"
        panel.allowedContentTypes = [UTType(filenameExtension: "sh3d") ?? .data]
        panel.nameFieldStringValue = "\(store.displayName).sh3d"
        if !isUntitled(store.id), let existingDir = store.url?.deletingLastPathComponent() {
            panel.directoryURL = existingDir
        }
        guard panel.runModal() == .OK, let targetURL = panel.url else {
            return false
        }
        await store.save(to: targetURL)
        guard store.lastError == nil else {
            return false
        }
        if let tempDir = untitledTempDirs.removeValue(forKey: store.id) {
            try? FileManager.default.removeItem(at: tempDir)
        }
        if let url = store.url {
            recordRecent(url)
        }
        return true
    }

    func saveActiveDocument() async {
        guard let store = StoreRegistry.shared.activeStore else { return }
        _ = await saveStore(store)
    }

    func saveActiveDocumentAs() async {
        guard let store = StoreRegistry.shared.activeStore else { return }
        _ = await saveStoreAs(store)
    }

    func exportActiveDocumentAsOBJ() async {
        guard let store = StoreRegistry.shared.activeStore else { return }
        let panel = NSSavePanel()
        panel.title = "Exporter en OBJ"
        panel.prompt = "Exporter"
        panel.allowedContentTypes = [UTType(filenameExtension: "obj") ?? .data]
        panel.nameFieldStringValue = "\(store.displayName).obj"
        if !isUntitled(store.id), let existingDir = store.url?.deletingLastPathComponent() {
            panel.directoryURL = existingDir
        }
        guard panel.runModal() == .OK, let selectedURL = panel.url else {
            return
        }

        let dirURL = selectedURL.deletingLastPathComponent()
        let rawBaseName = selectedURL.deletingPathExtension().lastPathComponent
        let baseName = rawBaseName.isEmpty ? store.displayName : rawBaseName
        let mtlFileName = "\(baseName).mtl"
        let objURL = dirURL.appendingPathComponent("\(baseName).obj")
        let mtlURL = dirURL.appendingPathComponent(mtlFileName)
        let document = store.document

        do {
            let exported = try await Task.detached {
                let parts = try SceneBuilder.build(document)
                return SceneExport.obj(parts, mtlFileName: mtlFileName)
            }.value
            try exported.obj.write(to: objURL, atomically: true, encoding: .utf8)
            try exported.mtl.write(to: mtlURL, atomically: true, encoding: .utf8)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "Impossible d'exporter le plan en OBJ"
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    func closeKeyWindow() {
        guard let keyWin = NSApp?.keyWindow else { return }
        pruneDeadWindows()
        if let tracked = trackedWindows[ObjectIdentifier(keyWin)] {
            let remainingForStore = trackedWindows.values.filter {
                $0.storeId == tracked.storeId && $0.window != nil
            }.count
            if remainingForStore <= 1, let store = StoreRegistry.shared.store(tracked.storeId) {
                if store.isModified {
                    closeStoreWithConfirmation(store)
                } else {
                    finishClosingStore(store.id)
                }
                return
            }
        }
        keyWin.performClose(nil)
    }

    func closeActiveDocument() {
        guard let store = StoreRegistry.shared.activeStore else { return }
        closeStoreWithConfirmation(store)
    }

    /// Called from NSWindowDelegate.windowShouldClose when the user clicks the red close button.
    func shouldCloseWindow(_ window: NSWindow) -> Bool {
        if SnapshotRunner.isEnabled {
            return true
        }
        pruneDeadWindows()
        guard let tracked = trackedWindows[ObjectIdentifier(window)] else {
            return true
        }
        let remainingForStore = trackedWindows.values.filter {
            $0.storeId == tracked.storeId && $0.window != nil
        }.count
        guard remainingForStore <= 1,
              let store = StoreRegistry.shared.store(tracked.storeId),
              store.isModified else {
            return true
        }

        switch runUnsavedChangesAlert(for: store) {
        case .alertFirstButtonReturn:
            // The alert already left the windowShouldClose call: closing it later must not ask again.
            discardChanges(of: store)
            Task { @MainActor in
                let saved = await self.saveStore(store)
                if saved {
                    self.finishClosingStore(store.id)
                }
            }
            return false
        case .alertSecondButtonReturn:
            discardChanges(of: store)
            return true
        default:
            return false
        }
    }

    /// Lets the next close of this document's windows go through without the unsaved-changes alert.
    private func discardChanges(of store: HomeStore) {
        discardingStoreIds.insert(store.id)
    }

    private func runUnsavedChangesAlert(for store: HomeStore) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Voulez-vous enregistrer les modifications apportées à « \(store.displayName) » ?"
        alert.informativeText = "Vos modifications seront perdues si vous ne les enregistrez pas."
        alert.addButton(withTitle: "Enregistrer")
        alert.addButton(withTitle: "Ne pas enregistrer")
        alert.addButton(withTitle: "Annuler")
        return alert.runModal()
    }

    private func closeStoreWithConfirmation(_ store: HomeStore) {
        // A close is already waiting for this document's alert: never open a second one on top.
        guard closingStoreIds.insert(store.id).inserted else { return }
        defer { closingStoreIds.remove(store.id) }
        if store.isModified {
            switch runUnsavedChangesAlert(for: store) {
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

    // MARK: - Responder-Safe Edit Dispatch

    private var isFirstResponderText: Bool {
        isTextEditing(in: NSApp?.keyWindow)
    }

    func performUndo(furnitureEditorActions: FurnitureEditorCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(Selector(("undo:")), to: nil, from: nil)
        } else if let furnitureEditorActions {
            furnitureEditorActions.undo()
        } else {
            StoreRegistry.shared.activeStore?.undo()
        }
    }

    func performRedo(furnitureEditorActions: FurnitureEditorCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(Selector(("redo:")), to: nil, from: nil)
        } else if let furnitureEditorActions {
            furnitureEditorActions.redo()
        } else {
            StoreRegistry.shared.activeStore?.redo()
        }
    }

    func performCut(planActions: PlanCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(#selector(NSText.cut(_:)), to: nil, from: nil)
        } else {
            planActions?.cut()
        }
    }

    func performCopy(planActions: PlanCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(#selector(NSText.copy(_:)), to: nil, from: nil)
        } else {
            planActions?.copy()
        }
    }

    func performPaste(planActions: PlanCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
        } else {
            planActions?.paste()
        }
    }

    func performDelete(planActions: PlanCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(#selector(NSText.delete(_:)), to: nil, from: nil)
        } else {
            planActions?.delete()
        }
    }

    func performSelectAll(planActions: PlanCommandActions?) {
        if isFirstResponderText {
            NSApp?.sendAction(#selector(NSResponder.selectAll(_:)), to: nil, from: nil)
        } else {
            planActions?.selectAll()
        }
    }

    private func finishClosingStore(_ storeId: UUID) {
        pruneDeadWindows()
        let before = Set(trackedWindows.keys)
        let windowsToClose = trackedWindows.values
            .filter { $0.storeId == storeId }
            .compactMap { $0.window }
        for window in windowsToClose {
            window.close()
        }
        StoreRegistry.shared.close(storeId)
        cleanupStoreTracking(storeId)
        pruneDeadWindows()
        let surviving = trackedWindows.compactMap(\.value.window)
        guard !surviving.isEmpty, before.isDisjoint(with: trackedWindows.keys),
              let keyWindow = NSApp?.keyWindow, !surviving.contains(keyWindow) else { return }
        // The closed document was the one SwiftUI had focused: the menus (Cmd-S, Cmd-1..4, Cmd-Q's target)
        // would stay bound to a scene that no longer exists. Focus a window that is still open.
        surviving[0].makeKeyAndOrderFront(nil)
    }

    private func cleanupStoreTracking(_ storeId: UUID) {
        discardingStoreIds.remove(storeId)
        closingStoreIds.remove(storeId)
        if let tempDir = untitledTempDirs.removeValue(forKey: storeId) {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }
}
#endif
