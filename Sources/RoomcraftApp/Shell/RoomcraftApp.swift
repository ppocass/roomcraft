#if os(macOS)
import SwiftUI
import RoomcraftCore

/// App entry (minimal socle; the shell arm replaces it with menus, open/save, MCP server, snapshot mode).
@main
struct RoomcraftApp: App {
    @StateObject private var registry = StoreRegistry.shared

    var body: some Scene {
        WindowGroup("Roomcraft", id: "launcher") {
            Text("Roomcraft").frame(minWidth: 480, minHeight: 320)
        }
        WindowGroup(RoomcraftWindowKind.plan.title, id: RoomcraftWindowKind.plan.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) { PlanEditorView(store: store) }
        }
        WindowGroup(RoomcraftWindowKind.orbit.title, id: RoomcraftWindowKind.orbit.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) { Orbit3DView(store: store) }
        }
        WindowGroup(RoomcraftWindowKind.walk.title, id: RoomcraftWindowKind.walk.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) { WalkView(store: store) }
        }
        WindowGroup(RoomcraftWindowKind.furniture.title, id: RoomcraftWindowKind.furniture.rawValue, for: WindowTarget.self) { $target in
            if let t = target, let store = registry.store(t.storeId) { FurnitureEditorView(store: store, pieceId: t.pieceId) }
        }
    }
}
#endif
