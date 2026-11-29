#if os(macOS)
import SwiftUI
import RoomcraftCore

/// 2D plan editor (placeholder, replaced by the plan arm).
struct PlanEditorView: View {
    @ObservedObject var store: HomeStore
    var body: some View {
        Text("Plan 2D : \(store.snapshot.walls.count) murs, \(store.snapshot.pieces.count) meubles")
            .frame(minWidth: 800, minHeight: 600)
    }
}
#endif
