#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import RoomcraftCore

@MainActor
private final class MenuActionBox: NSObject {
    let handler: @MainActor () -> Void

    init(_ handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    @objc func invoke(_ sender: Any?) {
        handler()
    }
}

@MainActor
private enum PlanCursors {
    static let diagonalResize: NSCursor = {
        let size = NSSize(width: 16, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.white.setStroke()
            let bg = NSBezierPath()
            bg.lineWidth = 3.2
            bg.lineCapStyle = .round
            bg.move(to: NSPoint(x: 3, y: 13))
            bg.line(to: NSPoint(x: 13, y: 3))
            bg.move(to: NSPoint(x: 3, y: 8.5))
            bg.line(to: NSPoint(x: 3, y: 13))
            bg.line(to: NSPoint(x: 7.5, y: 13))
            bg.move(to: NSPoint(x: 13, y: 7.5))
            bg.line(to: NSPoint(x: 13, y: 3))
            bg.line(to: NSPoint(x: 8.5, y: 3))
            bg.stroke()

            NSColor.black.setStroke()
            let fg = NSBezierPath()
            fg.lineWidth = 1.5
            fg.lineCapStyle = .round
            fg.move(to: NSPoint(x: 3, y: 13))
            fg.line(to: NSPoint(x: 13, y: 3))
            fg.move(to: NSPoint(x: 3, y: 8.5))
            fg.line(to: NSPoint(x: 3, y: 13))
            fg.line(to: NSPoint(x: 7.5, y: 13))
            fg.move(to: NSPoint(x: 13, y: 7.5))
            fg.line(to: NSPoint(x: 13, y: 3))
            fg.line(to: NSPoint(x: 8.5, y: 3))
            fg.stroke()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: 8, y: 8))
    }()
}

@MainActor
private final class PlanViewState: ObservableObject {
    @Published var viewport = PlanViewport()
    @Published var selectedLevelId: String?
    @Published var canvasSize: CGSize = .zero
    @Published var hasBuiltScene = false
    @Published var hasFittedInitially = false
    @Published var hasUserAdjustedViewport = false
    @Published var toolMode: PlanToolMode = .select
    @Published var editingElement: PlanEditableElement?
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
        hasBuiltScene = true
    }

    func fittedViewport(in size: CGSize) -> PlanViewport {
        let bounds = PlanBounds.compute(
            rooms: scene.rooms,
            walls: scene.walls,
            wallOutlines: scene.wallOutlines,
            pieces: scene.pieces,
            labels: scene.labels,
            dimensionLines: scene.dimensionLines
        )
        return PlanViewport.fitted(bounds: bounds, in: size, margin: 40.0)
    }

    func fitToPlan(size: CGSize, markUserAdjusted: Bool = true) {
        guard size.width > 10, size.height > 10 else { return }
        viewport = fittedViewport(in: size)
        hasFittedInitially = true
        if markUserAdjusted {
            hasUserAdjustedViewport = true
        }
    }
}

struct PlanEditorView: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.openWindow) private var openWindow

    @StateObject private var viewState = PlanViewState()
    @StateObject private var dragController = PlanDragController()
    @StateObject private var drawingController = PlanDrawingController()
    @State private var isInspectorVisible = true

    private var combinedOverlayPreview: PlanOverlayPreview {
        var preview = drawingController.overlayPreview(wallThickness: prefs.newWallThickness)
        if !dragController.snapGuides.isEmpty {
            preview.snapGuides.append(contentsOf: dragController.snapGuides)
        }
        if !dragController.ghostPieces.isEmpty {
            preview.ghostPieces = dragController.ghostPieces
        }
        if let bubble = dragController.valueBubble {
            preview.valueBubble = bubble
        }
        return preview
    }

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
                            drawingController.resetAll()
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
                Picker("Outil", selection: Binding(
                    get: { viewState.toolMode },
                    set: { setToolMode($0) }
                )) {
                    ForEach(PlanToolMode.allCases) { mode in
                        Text(mode.title)
                            .tag(mode)
                            .help("\(mode.title) (\(mode.shortcutHint))")
                    }
                }
                .pickerStyle(.segmented)

                Divider()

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
            if viewState.canvasSize.width > 10, viewState.canvasSize.height > 10, !viewState.hasFittedInitially {
                viewState.fitToPlan(size: viewState.canvasSize, markUserAdjusted: false)
            }
            registerSnapshotProvider()
        }
        .onChange(of: store.revision) { _, newRevision in
            dragController.handleRevisionChange(newRevision)
            viewState.rebuildScene(from: store.snapshot)
            if viewState.canvasSize.width > 10, viewState.canvasSize.height > 10, !viewState.hasFittedInitially {
                viewState.fitToPlan(size: viewState.canvasSize, markUserAdjusted: false)
            }
        }
        .onChange(of: store.lastError) { _, _ in
            dragController.clearPendingOverridesOnError()
        }
        .sheet(item: $viewState.editingElement) { element in
            PlanEditElementSheet(element: element, store: store) {
                viewState.editingElement = nil
            }
        }
        .sheet(isPresented: $drawingController.showWallSegmentPopover) {
            WallSegmentInputSheet(
                initialLengthCm: drawingController.wallPreviewLength,
                initialAngleDeg: drawingController.wallPreviewAngleDeg,
                onConfirm: { len, deg in
                    drawingController.commitWallSegmentFromInput(
                        lengthCm: len,
                        angleDegrees: deg,
                        scene: viewState.scene,
                        store: store
                    )
                },
                onCancel: {
                    drawingController.showWallSegmentPopover = false
                }
            )
        }
    }

    private var canvasArea: some View {
        GeometryReader { geo in
            ZStack {
                PlanCanvasView(
                    scene: viewState.scene,
                    viewport: viewState.viewport,
                    selection: store.selection,
                    toolMode: viewState.toolMode,
                    showGrid: prefs.showGrid,
                    lengthUnit: prefs.unit,
                    pieceOverrides: dragController.activePieceOverrides,
                    wallOverrides: dragController.activeWallOverrides,
                    roomOverrides: dragController.activeRoomOverrides,
                    dynamicDistances: dragController.dynamicDistances,
                    overlayPreview: combinedOverlayPreview
                )

                PlanInteractionView(callbacks: interactionCallbacks)

                if let placement = drawingController.pendingLabelPlacement {
                    InlineLabelEditorOverlay(
                        placement: placement,
                        canvasSize: geo.size,
                        onCommit: { text in
                            drawingController.commitLabel(
                                text: text,
                                at: placement.worldPoint,
                                scene: viewState.scene,
                                store: store
                            )
                        },
                        onCancel: {
                            drawingController.cancelPendingLabel()
                        }
                    )
                }
            }
            .onAppear {
                updateCanvasSize(geo.size)
            }
            .onChange(of: geo.size) { _, newSize in
                updateCanvasSize(newSize)
            }
        }
        .onCopyCommand {
            guard let xml = dragController.copySelection(store: store) else { return [] }
            return [NSItemProvider(object: xml as NSString)]
        }
        .onCutCommand {
            guard !store.selection.isEmpty,
                  let xml = dragController.copySelection(store: store) else { return [] }
            dragController.deleteSelection(store: store)
            return [NSItemProvider(object: xml as NSString)]
        }
        .onPasteCommand(of: [.utf8PlainText, .plainText]) { providers in
            if dragController.canPasteFromPasteboard() {
                dragController.pasteFromPasteboard(store: store, scene: viewState.scene)
                return
            }
            guard let provider = providers.first else { return }
            let dc = dragController
            let st = store
            let scene = viewState.scene
            provider.loadObject(ofClass: NSString.self) { item, _ in
                guard let str = (item as? NSString) as String? else { return }
                Task { @MainActor in
                    dc.pasteFromPasteboard(store: st, scene: scene, explicitXML: str)
                }
            }
        }
        .onDeleteCommand {
            dragController.deleteSelection(store: store)
        }
    }

    private var interactionCallbacks: PlanInteractionCallbacks {
        PlanInteractionCallbacks(
            isHandMode: viewState.toolMode == .hand,
            onPan: { delta in
                viewState.hasUserAdjustedViewport = true
                viewState.viewport.pan(by: delta)
            },
            onZoom: { factor, anchor in
                viewState.hasUserAdjustedViewport = true
                viewState.viewport.zoom(by: factor, around: anchor)
            },
            onSmartMagnify: { anchor in
                viewState.hasUserAdjustedViewport = true
                toggleSmartZoom(around: anchor)
            },
            onRotateBegan: {
                if viewState.toolMode == .select {
                    dragController.handleRotateBegan(scene: viewState.scene, store: store)
                }
            },
            onRotateChanged: { deltaDegrees, cmd, point in
                if viewState.toolMode == .select {
                    dragController.handleRotateChanged(
                        deltaDegrees: deltaDegrees,
                        commandPressed: cmd,
                        screenPoint: point,
                        viewport: viewState.viewport,
                        scene: viewState.scene,
                        store: store
                    )
                }
            },
            onRotateEnded: { cancelled in
                dragController.handleRotateEnded(cancelled: cancelled, scene: viewState.scene, store: store)
            },
            onMouseDown: { point, clickCount, shift, cmd in
                switch viewState.toolMode {
                case .select:
                    let result = dragController.handleMouseDown(
                        screenPoint: point,
                        clickCount: clickCount,
                        shiftPressed: shift,
                        viewport: viewState.viewport,
                        scene: viewState.scene,
                        store: store
                    )
                    if case .openEditSheet(let editable) = result {
                        viewState.editingElement = editable
                    }
                case .hand:
                    break
                case .wall, .room, .dimension, .text:
                    drawingController.handleMouseDown(
                        screenPoint: point,
                        clickCount: clickCount,
                        commandPressed: cmd,
                        mode: viewState.toolMode,
                        viewport: viewState.viewport,
                        scene: viewState.scene,
                        store: store
                    )
                }
            },
            onMouseDragged: { point, shift, option, cmd in
                if viewState.toolMode == .select {
                    dragController.handleMouseDragged(
                        screenPoint: point,
                        shiftPressed: shift,
                        optionPressed: option,
                        commandPressed: cmd,
                        viewport: viewState.viewport,
                        scene: viewState.scene
                    )
                }
            },
            onMouseUp: { _ in
                if viewState.toolMode == .select {
                    dragController.handleMouseUp(scene: viewState.scene, store: store)
                }
            },
            onMouseMoved: { point, cmd in
                drawingController.handleMouseMoved(
                    screenPoint: point,
                    commandPressed: cmd,
                    mode: viewState.toolMode,
                    viewport: viewState.viewport,
                    scene: viewState.scene
                )
            },
            onFlagsChanged: { shift, option, cmd in
                if viewState.toolMode == .select {
                    dragController.handleModifierFlagsChanged(
                        shiftPressed: shift,
                        optionPressed: option,
                        commandPressed: cmd,
                        viewport: viewState.viewport,
                        scene: viewState.scene
                    )
                }
            },
            onMoveByStep: { dx, dy in
                dragController.moveSelection(dx: dx, dy: dy, scene: viewState.scene, store: store)
            },
            onEscape: {
                if dragController.isInteractionInProgress {
                    dragController.cancelActiveGesture()
                }
                if drawingController.hasActiveTrace {
                    drawingController.handleEscape(scene: viewState.scene, store: store)
                }
                viewState.toolMode = .select
            },
            onEnterKey: {
                if viewState.toolMode == .wall, !drawingController.wallChainPoints.isEmpty {
                    drawingController.showWallSegmentPopover = true
                    return true
                }
                return false
            },
            onSetToolMode: { mode in
                setToolMode(mode)
            },
            onCopy: {
                dragController.copySelection(store: store) != nil
            },
            onCut: {
                guard !store.selection.isEmpty else { return false }
                dragController.cutSelection(store: store)
                return true
            },
            onPaste: {
                guard dragController.canPasteFromPasteboard() else { return false }
                dragController.pasteFromPasteboard(store: store, scene: viewState.scene)
                return true
            },
            onDelete: {
                guard !store.selection.isEmpty else { return false }
                dragController.deleteSelection(store: store)
                return true
            },
            onDuplicate: {
                guard !store.selection.isEmpty else { return false }
                dragController.duplicateSelection(store: store)
                return true
            },
            onSelectAll: {
                dragController.selectAllInCurrentLevel(scene: viewState.scene, store: store)
            },
            canCopy: {
                !store.selection.isEmpty
            },
            canPaste: {
                dragController.canPasteFromPasteboard()
            },
            cursorForPoint: { point, isSpaceHeld, isDragging in
                cursorForPoint(point, isSpaceHeld: isSpaceHeld, isDragging: isDragging)
            },
            buildContextMenu: { point in
                buildContextMenu(at: point)
            }
        )
    }

    private func setToolMode(_ mode: PlanToolMode) {
        guard viewState.toolMode != mode else { return }
        if dragController.isInteractionInProgress {
            dragController.cancelActiveGesture()
        }
        drawingController.resetAll()
        viewState.toolMode = mode
    }

    private func cursorForPoint(_ point: CGPoint, isSpaceHeld: Bool, isDragging: Bool) -> NSCursor {
        if isSpaceHeld || viewState.toolMode == .hand {
            return isDragging ? .closedHand : .openHand
        }
        switch viewState.toolMode {
        case .hand:
            return isDragging ? .closedHand : .openHand
        case .wall, .room, .dimension:
            return .crosshair
        case .text:
            return .iBeam
        case .select:
            if let handle = PlanGeometryMath.hitTestHandle(
                screenPoint: point,
                selection: store.selection,
                scene: viewState.scene,
                viewport: viewState.viewport,
                pieceOverrides: dragController.activePieceOverrides
            ) {
                switch handle {
                case .pieceRotate:
                    return .pointingHand
                case .pieceElevation, .pieceHeight:
                    return .resizeUpDown
                case .pieceResize:
                    return PlanCursors.diagonalResize
                case .wallStart, .wallEnd, .roomVertex:
                    return .crosshair
                }
            }
            return .arrow
        }
    }

    private func buildContextMenu(at screenPoint: CGPoint) -> NSMenu? {
        let worldPoint = viewState.viewport.worldPoint(for: screenPoint)
        if let hitId = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: viewState.scene,
            scale: viewState.viewport.scale,
            pieceOverrides: dragController.activePieceOverrides
        ) {
            if !store.selection.contains(hitId) {
                store.selection = [hitId]
            }
        } else {
            store.selection = []
        }

        let menu = NSMenu()

        func addItem(_ title: String, enabled: Bool = true, action: @escaping @MainActor () -> Void) {
            let box = MenuActionBox(action)
            let item = NSMenuItem(title: title, action: #selector(MenuActionBox.invoke(_:)), keyEquivalent: "")
            item.target = box
            item.representedObject = box
            item.isEnabled = enabled
            menu.addItem(item)
        }

        let singleEditable: PlanEditableElement? = store.selection.count == 1
            ? store.selection.first.flatMap { dragController.editableElement(for: $0, in: viewState.scene) }
            : nil

        addItem("Modifier...", enabled: singleEditable != nil) {
            if let singleEditable {
                viewState.editingElement = singleEditable
            }
        }

        addItem("Dupliquer", enabled: !store.selection.isEmpty) {
            dragController.duplicateSelection(store: store)
        }

        addItem("Supprimer", enabled: !store.selection.isEmpty) {
            dragController.deleteSelection(store: store)
        }

        menu.addItem(.separator())

        addItem("Copier", enabled: !store.selection.isEmpty) {
            _ = dragController.copySelection(store: store)
        }

        addItem("Coller", enabled: dragController.canPasteFromPasteboard()) {
            dragController.pasteFromPasteboard(store: store, scene: viewState.scene)
        }

        menu.addItem(.separator())

        let hasSelectedPiece = viewState.scene.pieces.contains { store.selection.contains($0.id) }
        addItem("Pivoter de 90°", enabled: hasSelectedPiece) {
            _ = dragController.rotateSelection90Degrees(scene: viewState.scene, store: store)
        }

        if store.selection.count == 1,
           let pieceId = store.selection.first,
           viewState.scene.pieces.contains(where: { $0.id == pieceId }),
           (try? FurnitureBaking.recipe(pieceId: pieceId, in: store.document)) != nil {
            addItem("Modifier ce meuble") {
                openWindow(
                    id: RoomcraftWindowKind.furniture.rawValue,
                    value: WindowTarget(storeId: store.id, pieceId: pieceId)
                )
            }
        }

        return menu
    }

    private func toggleSmartZoom(around anchor: CGPoint) {
        let fitted = viewState.fittedViewport(in: viewState.canvasSize)
        if abs(viewState.viewport.scale - 1.0) < 0.02 {
            viewState.viewport = fitted
        } else {
            viewState.viewport.zoomTo(scale: 1.0, around: anchor)
        }
    }

    private func updateCanvasSize(_ size: CGSize) {
        guard size.width > 10, size.height > 10 else { return }
        viewState.canvasSize = size
        if !viewState.hasBuiltScene {
            viewState.rebuildScene(from: store.snapshot)
        }
        if !viewState.hasFittedInitially || !viewState.hasUserAdjustedViewport {
            viewState.fitToPlan(size: size, markUserAdjusted: false)
        }
    }

    private func zoomFromCenter(by factor: Double) {
        viewState.hasUserAdjustedViewport = true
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
                toolMode: .select,
                showGrid: AppPreferences.shared.showGrid,
                lengthUnit: AppPreferences.shared.unit,
                pieceOverrides: [:],
                wallOverrides: [:],
                roomOverrides: [:],
                dynamicDistances: nil,
                overlayPreview: PlanOverlayPreview()
            )
            .frame(width: renderSize.width, height: renderSize.height)

            let renderer = ImageRenderer(content: canvas)
            renderer.scale = 1.0
            return renderer.nsImage
        }
    }
}
#endif
