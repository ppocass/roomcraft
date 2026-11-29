#if os(macOS)
import SwiftUI
import RoomcraftCore

/// First-person walk mode (placeholder, replaced by the 3D arm).
struct WalkView: View {
    @ObservedObject var store: HomeStore
    var body: some View {
        Text("Promenade (ZQSD, E, Espace, Maj)").frame(minWidth: 800, minHeight: 600)
    }
}
#endif
