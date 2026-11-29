#if os(macOS)
import SwiftUI
import RoomcraftCore

@main
struct RoomcraftApp: App {
    @State private var scene = SceneDocument(name: "Roomcraft")

    var body: some Scene {
        WindowGroup("Roomcraft — 2D / 3D") {
            ContentView(scene: $scene)
        }
        WindowGroup("Walk Mode", id: "walk-view") {
            WalkPlaceholderView(scene: scene)
        }
    }
}

struct ContentView: View {
    @Binding var scene: SceneDocument
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 16) {
            Text(scene.name)
                .font(.title2.bold())
            Text("Walls: \(scene.walls.count)")
                .foregroundStyle(.secondary)
            Button("Open Walk Mode Window") {
                openWindow(id: "walk-view")
            }
        }
        .padding(32)
        .frame(minWidth: 640, minHeight: 420)
    }
}

struct WalkPlaceholderView: View {
    let scene: SceneDocument

    var body: some View {
        VStack(spacing: 12) {
            Text("Walk Mode (ZQSD / E / Space)")
                .font(.headline)
            Text("Scene: \(scene.name)")
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 520, minHeight: 360)
    }
}
#endif
