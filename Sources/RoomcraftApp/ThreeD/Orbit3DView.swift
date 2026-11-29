#if os(macOS)
import SwiftUI
import RoomcraftCore

/// Orbit 3D view (placeholder, replaced by the 3D arm).
struct Orbit3DView: View {
    @ObservedObject var store: HomeStore
    var body: some View {
        Text("Vue 3D : \(store.snapshot.walls.count) murs").frame(minWidth: 800, minHeight: 600)
    }
}
#endif
