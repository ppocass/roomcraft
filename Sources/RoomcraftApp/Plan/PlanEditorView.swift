#if os(macOS)
import SwiftUI
import RoomcraftCore

@MainActor
private final class PlanViewState: ObservableObject {
    @Published var viewport = PlanViewport()
    @Published var selectedLevelId: String?
    @Published var canvasSize: CGSize = .zero
    @Published var hasFittedInitially = false
    @Published var scene = LevelSceneData(
        levels: [],
        selectedLevelId: nil,
        rooms: [],
        walls: [],
        wallOutlines: [:],
        pieces: [],
        labels: [],
        dimensionLines: []
    )

    func rebuildScene(from snapshot: HomeSnapshot) {
        scene = LevelSceneData.build(from: snapshot, selectedLevelId: selectedLevelId)
        if selectedLevelId != scene.selectedLevelId {
            selectedLevelId = scene.selectedLevelId
        }
    }

    func fitToPlan(size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        let bounds = PlanBounds.compute(
            rooms: scene.rooms,
            walls: scene.walls,
            wallOutlines: scene.wallOutlines,
            pieces: scene.pieces,
            labels: scene.labels,
            dimensionLines: scene.dimensionLines
        )
        viewport = PlanViewport.fitted(bounds: bounds, in: size, margin: 40.0)
    }
}

struct PlanEditorView: View {
    @ObservedObject var store: HomeStore
    @Environment(\.openWindow) private var openWindow

    @StateObject private var viewState = PlanViewState()
    @StateObject private var dragController = PlanDragController()
    @State private var isInspectorVisible = true

    var body: some View {
        HStack(spacing: 0) {
            canvasArea
            if isInspectorVisible {
                Divider()
                PlanInspectorView(store: store)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                if viewState.scene.levels.count > 1 {
                    Picker("Niveau", selection: Binding(
                        get: { viewState.selectedLevelId ?? "" },
                        set: { next in
                            viewState.selectedLevelId = next.isEmpty ? nil : next
                            viewState.rebuildScene(from: store.snapshot)
                        }
                    )) {
                        ForEach(viewState.scene.levels, id: \.id) { level in
                            Text(level.name.isEmpty ? "Niveau \(level.elevationIndex)" : level.name)
                                .tag(level.id)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }

            ToolbarItemGroup(placement: .principal) {
                Button("-") {
                    zoomFromCenter(by: 1.0 / 1.25)
                }
                .help("Zoom arrière")

                Button("+") {
                    zoomFromCenter(by: 1.25)
                }
                .help("Zoom avant")

                Button("Ajuster") {
                    viewState.fitToPlan(size: viewState.canvasSize)
                }
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button("Vue 3D") {
                    openWindow(
                        id: RoomcraftWindowKind.orbit.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }

                Button("Promenade") {
                    openWindow(
                        id: RoomcraftWindowKind.walk.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }

                Button("Nouveau meuble") {
                    openWindow(
                        id: RoomcraftWindowKind.furniture.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }

                Button {
                    isInspectorVisible.toggle()
                } label: {
                    Label("Inspecteur", systemImage: "sidebar.right")
                }
                .help("Afficher ou masquer l'inspecteur")
            }
        }
        .onAppear {
            viewState.rebuildScene(from: store.snapshot)
            registerSnapshotProvider()
        }
        .onChange(of: store.revision) { _, newRevision in
            dragController.handleRevisionChange(newRevision)
            viewState.rebuildScene(from: store.snapshot)
        }
        .onChange(of: store.lastError) { _, _ in
            dragController.pendingCommitOverrides = [:]
        }
    }

    private var canvasArea: some View {
        GeometryReader { geo in
            ZStack {
                PlanCanvasView(
                    scene: viewState.scene,
                    viewport: viewState.viewport,
                    selection: store.selection,
                    pieceOverrides: dragController.activePieceOverrides,
                    dynamicDistances: dragController.dynamicDistances
                )

                PlanInteractionView(callbacks: interactionCallbacks)
            }
            .onAppear {
                updateCanvasSize(geo.size)
            }
            .onChange(of: geo.size) { _, newSize in
                updateCanvasSize(newSize)
            }
        }
    }

    private var interactionCallbacks: PlanInteractionCallbacks {
        PlanInteractionCallbacks(
            onPan: { delta in
                viewState.viewport.pan(by: delta)
            },
            onZoom: { factor, anchor in
                viewState.viewport.zoom(by: factor, around: anchor)
            },
            onMouseDown: { point, shift in
                dragController.handleMouseDown(
                    screenPoint: point,
                    shiftPressed: shift,
                    viewport: viewState.viewport,
                    scene: viewState.scene,
                    store: store
                )
            },
            onMouseDragged: { point, option in
                dragController.handleMouseDragged(
                    screenPoint: point,
                    optionPressed: option,
                    viewport: viewState.viewport,
                    scene: viewState.scene
                )
            },
            onMouseUp: { _ in
                dragController.handleMouseUp(scene: viewState.scene, store: store)
            },
            onMoveByStep: { dx, dy in
                dragController.moveSelection(dx: dx, dy: dy, scene: viewState.scene, store: store)
            },
            onRotateSelection: {
                dragController.rotateSelection90Degrees(scene: viewState.scene, store: store)
            }
        )
    }

    private func updateCanvasSize(_ size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        viewState.canvasSize = size
        if !viewState.hasFittedInitially {
            viewState.fitToPlan(size: size)
            viewState.hasFittedInitially = true
        }
    }

    private func zoomFromCenter(by factor: Double) {
        let center = CGPoint(
            x: max(viewState.canvasSize.width, 1.0) / 2.0,
            y: max(viewState.canvasSize.height, 1.0) / 2.0
        )
        viewState.viewport.zoom(by: factor, around: center)
    }

    private func registerSnapshotProvider() {
        store.snapshotProviders[.plan] = { [weak store, weak viewState] in
            guard let store else { return nil }
            let currentLevel = viewState?.selectedLevelId
            let currentScene = LevelSceneData.build(from: store.snapshot, selectedLevelId: currentLevel)

            let renderSize: CGSize
            if let size = viewState?.canvasSize, size.width > 10, size.height > 10 {
                renderSize = size
            } else {
                renderSize = CGSize(width: 1000, height: 700)
            }

            let renderViewport: PlanViewport
            if let viewState, viewState.hasFittedInitially, viewState.canvasSize.width > 10, viewState.canvasSize.height > 10 {
                renderViewport = viewState.viewport
            } else {
                let bounds = PlanBounds.compute(
                    rooms: currentScene.rooms,
                    walls: currentScene.walls,
                    wallOutlines: currentScene.wallOutlines,
                    pieces: currentScene.pieces,
                    labels: currentScene.labels,
                    dimensionLines: currentScene.dimensionLines
                )
                renderViewport = PlanViewport.fitted(bounds: bounds, in: renderSize, margin: 40.0)
            }

            let canvas = PlanCanvasView(
                scene: currentScene,
                viewport: renderViewport,
                selection: store.selection,
                pieceOverrides: [:],
                dynamicDistances: nil
            )
            .frame(width: renderSize.width, height: renderSize.height)

            let renderer = ImageRenderer(content: canvas)
            renderer.scale = 1.0
            return renderer.nsImage
        }
    }
}
#endif
