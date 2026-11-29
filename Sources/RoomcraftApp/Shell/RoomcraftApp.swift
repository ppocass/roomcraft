#if os(macOS)
import AppKit
import RoomcraftCore
import SwiftUI

@main
struct RoomcraftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var registry = StoreRegistry.shared
    @StateObject private var coordinator = AppCoordinator.shared

    init() {
        SnapshotRunner.shared.armWatchdogIfNeeded()
    }

    var body: some Scene {
        WindowGroup("Roomcraft", id: "launcher") {
            LauncherView()
        }

        WindowGroup(RoomcraftWindowKind.plan.title, id: RoomcraftWindowKind.plan.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) {
                DocumentWindowContainer(store: store, kind: .plan) {
                    PlanEditorView(store: store)
                }
            }
        }

        WindowGroup(RoomcraftWindowKind.orbit.title, id: RoomcraftWindowKind.orbit.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) {
                DocumentWindowContainer(store: store, kind: .orbit) {
                    Orbit3DView(store: store)
                }
            }
        }

        WindowGroup(RoomcraftWindowKind.walk.title, id: RoomcraftWindowKind.walk.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) {
                DocumentWindowContainer(store: store, kind: .walk) {
                    WalkView(store: store)
                }
            }
        }

        WindowGroup(RoomcraftWindowKind.furniture.title, id: RoomcraftWindowKind.furniture.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) {
                DocumentWindowContainer(store: store, kind: .furniture) {
                    FurnitureEditorView(store: store, pieceId: t.pieceId)
                }
            }
        }
        .commands {
            RoomcraftCommands(coordinator: coordinator)
        }
        Settings {
            PreferencesView()
        }

        Window("Raccourcis clavier et gestes", id: "shortcuts") {
            ShortcutsView()
        }
        .defaultSize(width: 640, height: 580)
    }
}

/// Wraps each document view to maintain window title, active-store tracking,
/// openWindow registration, and error alerts.
private struct DocumentWindowContainer<Content: View>: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var coordinator = AppCoordinator.shared
    let kind: RoomcraftWindowKind
    @ViewBuilder let content: () -> Content
    @Environment(\.openWindow) private var openWindow

    private var windowTitle: String {
        "\(store.displayName) — \(kind.title)"
    }

    var body: some View {
        content()
            .navigationTitle(windowTitle)
            .background(
                WindowObserverView(
                    storeId: store.id,
                    kind: kind,
                    isModified: store.isModified,
                    representedURL: coordinator.isUntitled(store.id) ? nil : store.url
                )
            )
            .onAppear {
                AppCoordinator.shared.registerOpenWindow { k, target in
                    openWindow(id: k.rawValue, value: target)
                }
            }
            .alert("Erreur", isPresented: Binding(
                get: { !SnapshotRunner.isEnabled && store.lastError != nil },
                set: { if !$0 { store.lastError = nil } }
            )) {
                Button("OK", role: .cancel) {
                    store.lastError = nil
                }
            } message: {
                Text(store.lastError ?? "")
            }
    }
}

/// Tracks when the enclosing NSWindow becomes main/key to update StoreRegistry.shared.activeStoreId,
/// and registers the NSWindow for close/snapshot operations without auto-closing the store.
private struct WindowObserverView: NSViewRepresentable {
    let storeId: UUID
    let kind: RoomcraftWindowKind
    let isModified: Bool
    let representedURL: URL?

    func makeNSView(context: Context) -> ObserverNSView {
        ObserverNSView(
            storeId: storeId,
            kind: kind,
            isModified: isModified,
            representedURL: representedURL
        )
    }

    func updateNSView(_ nsView: ObserverNSView, context: Context) {
        nsView.update(
            storeId: storeId,
            kind: kind,
            isModified: isModified,
            representedURL: representedURL
        )
    }

    static func dismantleNSView(_ nsView: ObserverNSView, coordinator: ()) {
        nsView.cleanup()
    }

    final class ObserverNSView: NSView {
        private var storeId: UUID
        private var kind: RoomcraftWindowKind
        private var isModified: Bool
        private var representedURL: URL?
        private var tokens: [NSObjectProtocol] = []
        private weak var observedWindow: NSWindow?
        private var closeDelegate: WindowCloseDelegate?

        private final class WindowCloseDelegate: NSObject, NSWindowDelegate {
            nonisolated(unsafe) weak var previousDelegate: (any NSWindowDelegate)?

            nonisolated override func responds(to aSelector: Selector!) -> Bool {
                if super.responds(to: aSelector) {
                    return true
                }
                guard Thread.isMainThread, let prev = previousDelegate else { return false }
                return prev.responds(to: aSelector)
            }

            nonisolated override func forwardingTarget(for aSelector: Selector!) -> Any? {
                if Thread.isMainThread, let prev = previousDelegate, prev.responds(to: aSelector) {
                    return prev
                }
                return super.forwardingTarget(for: aSelector)
            }

            @MainActor
            func windowShouldClose(_ sender: NSWindow) -> Bool {
                if let prev = previousDelegate,
                   prev.responds(to: #selector(NSWindowDelegate.windowShouldClose(_:))),
                   prev.windowShouldClose?(sender) == false {
                    return false
                }
                return AppCoordinator.shared.shouldCloseWindow(sender)
            }

            @MainActor
            func windowWillClose(_ notification: Notification) {
                if let prev = previousDelegate,
                   prev.responds(to: #selector(NSWindowDelegate.windowWillClose(_:))) {
                    prev.windowWillClose?(notification)
                }
            }
        }

        init(storeId: UUID, kind: RoomcraftWindowKind, isModified: Bool, representedURL: URL?) {
            self.storeId = storeId
            self.kind = kind
            self.isModified = isModified
            self.representedURL = representedURL
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func update(storeId: UUID, kind: RoomcraftWindowKind, isModified: Bool, representedURL: URL?) {
            let changed = self.storeId != storeId || self.kind != kind
            self.storeId = storeId
            self.kind = kind
            self.isModified = isModified
            self.representedURL = representedURL
            if let window = observedWindow {
                if changed {
                    AppCoordinator.shared.registerWindow(window, storeId: storeId, kind: kind)
                }
                installCloseDelegateIfNeeded(on: window)
                syncWindowDocumentState(window)
            }
        }

        private func installCloseDelegateIfNeeded(on window: NSWindow) {
            if closeDelegate == nil {
                closeDelegate = WindowCloseDelegate()
            }
            guard let closeDelegate else { return }
            if window.delegate !== closeDelegate {
                if let current = window.delegate, current !== closeDelegate {
                    closeDelegate.previousDelegate = current
                }
                window.delegate = closeDelegate
            }
        }

        private func syncWindowDocumentState(_ window: NSWindow) {
            if window.isDocumentEdited != isModified {
                window.isDocumentEdited = isModified
            }
            if window.representedURL != representedURL {
                window.representedURL = representedURL
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            cleanup()
            guard let window else { return }
            observedWindow = window

            AppCoordinator.shared.registerWindow(window, storeId: storeId, kind: kind)
            installCloseDelegateIfNeeded(on: window)
            syncWindowDocumentState(window)
            if window.isMainWindow || window.isKeyWindow {
                StoreRegistry.shared.activeStoreId = storeId
            }

            let center = NotificationCenter.default
            tokens.append(center.addObserver(
                forName: NSWindow.didBecomeMainNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    StoreRegistry.shared.activeStoreId = self.storeId
                    if let window = self.observedWindow {
                        self.installCloseDelegateIfNeeded(on: window)
                    }
                }
            })

            tokens.append(center.addObserver(
                forName: NSWindow.didBecomeKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    StoreRegistry.shared.activeStoreId = self.storeId
                    if let window = self.observedWindow {
                        self.installCloseDelegateIfNeeded(on: window)
                    }
                }
            })

            tokens.append(center.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak window] _ in
                Task { @MainActor in
                    guard let window else { return }
                    AppCoordinator.shared.unregisterWindow(window)
                }
            })
        }

        func cleanup() {
            for token in tokens {
                NotificationCenter.default.removeObserver(token)
            }
            tokens.removeAll()
            if let old = observedWindow {
                if old.delegate === closeDelegate {
                    old.delegate = closeDelegate?.previousDelegate
                }
                closeDelegate = nil
                AppCoordinator.shared.unregisterWindow(old)
                observedWindow = nil
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        SnapshotRunner.shared.armWatchdogIfNeeded()
        if !SnapshotRunner.isEnabled {
            MCPServerController.shared.startIfConfigured()
            AutosaveController.shared.start()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let sh3dURLs = urls.filter { $0.pathExtension.lowercased() == "sh3d" }
        let toOpen = sh3dURLs.isEmpty ? urls : sh3dURLs
        for url in toOpen {
            AppCoordinator.shared.openPlanSafely(url: url, kind: .plan)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if SnapshotRunner.isEnabled {
            return .terminateNow
        }

        let modifiedStores = StoreRegistry.shared.stores.values.filter { $0.isModified }
        guard !modifiedStores.isEmpty else {
            return .terminateNow
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        if modifiedStores.count == 1, let doc = modifiedStores.first {
            alert.messageText = "Voulez-vous enregistrer les modifications apportées à « \(doc.displayName) » ?"
        } else {
            alert.messageText = "\(modifiedStores.count) documents contiennent des modifications non enregistrées. Voulez-vous les enregistrer ?"
        }
        alert.informativeText = "Vos modifications seront perdues si vous ne les enregistrez pas."
        alert.addButton(withTitle: "Enregistrer")
        alert.addButton(withTitle: "Ne pas enregistrer")
        alert.addButton(withTitle: "Annuler")

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            Task { @MainActor in
                for store in modifiedStores {
                    let saved = await AppCoordinator.shared.saveStore(store)
                    if !saved {
                        NSApp.reply(toApplicationShouldTerminate: false)
                        return
                    }
                }
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater

        case .alertSecondButtonReturn:
            return .terminateNow

        default:
            return .terminateCancel
        }
    }
}
#endif
