#if os(macOS)
import SwiftUI
import RoomcraftCore

/// Custom furniture editor (placeholder, replaced by the furniture arm).
/// pieceId nil = new piece, else re-edit the recipe stored in app-meta.json for that piece.
struct FurnitureEditorView: View {
    @ObservedObject var store: HomeStore
    var pieceId: String?
    var body: some View {
        Text("Éditeur de meuble \(pieceId ?? "(nouveau)")").frame(minWidth: 900, minHeight: 600)
    }
}
#endif
