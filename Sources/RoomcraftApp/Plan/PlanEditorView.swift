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
        groups: [],
        topLevelGroupIds: [],
        labels: [],
        dimensionLines: []
    )

    /// Piece id -> icon drawn on the plan. Images are decoded once per archive entry.
    @Published var pieceImages: [String: NSImage] = [:]
    /// Background image of the plan (scanned plan), nil when absent or hidden.
    @Published var background: PlanBackgroundDrawing?
    private var imageCache: [String: NSImage] = [:]

    func rebuildScene(from snapshot: HomeSnapshot, homeXML: XDocument, archive: Sh3dArchive? = nil) {
        scene = LevelSceneData.build(from: snapshot, homeXML: homeXML, selectedLevelId: selectedLevelId)
        if let archive {
            var images: [String: NSImage] = [:]
            for (id, path) in scene.pieceIconPaths {
                if let cached = imageCache[path] {
                    images[id] = cached
                } else if let data = archive[path], let image = NSImage(data: data) {
                    imageCache[path] = image
                    images[id] = image
                }
            }
            if let ghost = pieceImages["catalog-ghost"] { images["catalog-ghost"] = ghost }
            pieceImages = images

            if let spec = PlanBackgroundImage.find(in: homeXML, level: scene.selectedLevelId), spec.visible,
               let image = imageCache[spec.image] ?? archive[spec.image].flatMap(NSImage.init(data:)) {
                imageCache[spec.image] = image
                let rep = image.representations.first
                let pw = Double(rep?.pixelsWide ?? Int(image.size.width))
                let ph = Double(rep?.pixelsHigh ?? Int(image.size.height))
                let r = spec.planRect(pixelWidth: pw, pixelHeight: ph)
                background = PlanBackgroundDrawing(image: image, worldRect: CGRect(x: r.x, y: r.y, width: r.width, height: r.height))
            } else {
                background = nil
            }
        }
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
    @AppStorage("catalog.panelVisible") private var isCatalogVisible = true
    /// Ghost of a catalog piece dragged over the plan.
    @State private var catalogGhost: HomePiece?
    @State private var backgroundImport: PendingBackgroundImage?
    @State private var autoScrollTask: Task<Void, Never>?
    @State private var appActivationTick = 0
    /// NSPasteboard.changeCount at the last check: any copy in any window changes it, so "Coller" availability is
    /// recomputed from the real pasteboard and not from a per-window counter.
    @State private var pasteboardChangeCount = NSPasteboard.general.changeCount
    @State private var pasteboardWatchTask: Task<Void, Never>?
    /// Last screen position of the cursor over the canvas, reused when a modifier key changes without movement.
    @State private var lastCanvasMousePoint: CGPoint?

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
        preview.marqueeRect = dragController.marqueeWorldRect
        if let catalogGhost {
            preview.ghostPieces.append(catalogGhost)
        }
        return preview
    }

    var body: some View {
        HStack(spacing: 0) {
            if isCatalogVisible {
                PlanLeftPanel(store: store) { piece in
                    addCatalogPiece(piece)
                }
                Divider()
            }
            canvasArea
            if isInspectorVisible {
                Divider()
                PlanInspectorView(store: store)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    isCatalogVisible.toggle()
                } label: {
                    Label("Meubles", systemImage: "sidebar.left")
                }
                .keyboardShortcut("l", modifiers: .command)
                .help("Afficher ou masquer la bibliothèque de meubles (Cmd L)")

                if viewState.scene.levels.count > 1 {
                    Picker("Niveau", selection: Binding(
                        get: { viewState.selectedLevelId ?? "" },
                        set: { next in
                            viewState.selectedLevelId = next.isEmpty ? nil : next
                            viewState.rebuildScene(from: store.snapshot, homeXML: store.document.home, archive: store.document.archive)
                            drawingController.resetAll()
                        }
                    )) {
                        ForEach(viewState.scene.levels, id: \.id) { level in
                            Text(level.name.isEmpty ? "Niveau \(level.elevationIndex)" : level.name)
                                .tag(level.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .help("Choisir le niveau actif")
                }
            }

            ToolbarItemGroup(placement: .principal) {
                ControlGroup {
                    ForEach(PlanToolMode.allCases) { mode in
                        Toggle(mode.title, isOn: Binding(
                            get: { viewState.toolMode == mode },
                            set: { isOn in
                                if isOn || viewState.toolMode == mode {
                                    setToolMode(mode)
                                }
                            }
                        ))
                        .toggleStyle(.button)
                        .help("\(mode.title) (\(mode.shortcutHint))")
                    }
                }

                Divider()

                Button("-") {
                    zoomFromCenter(by: 1.0 / 1.25)
                }
                .help("Zoom arrière (Cmd -)")

                Button("+") {
                    zoomFromCenter(by: 1.25)
                }
                .help("Zoom avant (Cmd +)")

                Button("Ajuster") {
                    viewState.fitToPlan(size: viewState.canvasSize)
                }
                .help("Ajuster la vue (Cmd 0)")
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button("Vue 3D") {
                    openWindow(
                        id: RoomcraftWindowKind.orbit.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }
                .help("Ouvrir la vue 3D (Cmd 2)")

                Button("Promenade") {
                    openWindow(
                        id: RoomcraftWindowKind.walk.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }
                .help("Ouvrir la promenade (Cmd 3)")

                Button("Nouveau meuble") {
                    openWindow(
                        id: RoomcraftWindowKind.furniture.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }
                .help("Ouvrir l'éditeur de meuble (Cmd 4)")

                Menu {
                    Button("Importer une image de fond...") { chooseBackgroundImage() }
                    let current = store.document.ownBackgroundImage(level: backgroundLevel)
                    Button(current?.visible == false ? "Afficher l'image de fond" : "Masquer l'image de fond") {
                        let level = backgroundLevel
                        let visible = current?.visible == false
                        store.applyDocument(visible ? "Afficher l'image de fond" : "Masquer l'image de fond") { doc in
                            try doc.setBackgroundImageVisible(visible, level: level)
                        }
                    }
                    .disabled(current == nil)
                    Button("Supprimer l'image de fond") {
                        let level = backgroundLevel
                        store.applyDocument("Supprimer l'image de fond") { doc in
                            try doc.removeBackgroundImage(level: level)
                        }
                    }
                    .disabled(current == nil)
                } label: {
                    Label("Image de fond", systemImage: "photo")
                }
                .help("Mettre un plan scanné ou une photo sous le plan pour dessiner les murs par-dessus")

                Button {
                    isInspectorVisible.toggle()
                } label: {
                    Label("Inspecteur", systemImage: "sidebar.right")
                }
                .help("Afficher ou masquer l'inspecteur")
            }
        }
        .focusedSceneValue(\.planActions, currentPlanActions)
        .onAppear {
            viewState.rebuildScene(from: store.snapshot, homeXML: store.document.home, archive: store.document.archive)
            if viewState.canvasSize.width > 10, viewState.canvasSize.height > 10, !viewState.hasFittedInitially {
                viewState.fitToPlan(size: viewState.canvasSize, markUserAdjusted: false)
            }
            registerSnapshotProvider()
            startPasteboardWatch()
            // A "Modifier..." request made before this Plan window existed is applied now that the scene is built.
            if let pendingId = store.editRequest {
                handleEditRequest(pendingId)
            }
        }
        .onDisappear {
            autoScrollTask?.cancel()
            autoScrollTask = nil
            pasteboardWatchTask?.cancel()
            pasteboardWatchTask = nil
            dragController.cancelActiveGesture()
            drawingController.resetAll()
            store.snapshotProviders[.plan] = nil
        }
        .onChange(of: store.revision) { _, newRevision in
            dragController.handleRevisionChange(newRevision, store: store)
            viewState.rebuildScene(from: store.snapshot, homeXML: store.document.home, archive: store.document.archive)
            if viewState.canvasSize.width > 10, viewState.canvasSize.height > 10, !viewState.hasFittedInitially {
                viewState.fitToPlan(size: viewState.canvasSize, markUserAdjusted: false)
            }
        }
        .onChange(of: store.lastError) { _, _ in
            dragController.clearPendingOverridesOnError()
        }
        .onChange(of: store.editRequest) { _, id in
            handleEditRequest(id)
        }
        .onChange(of: dragController.needsAutoScrollTimer) { _, needed in
            updateAutoScrollLoop(active: needed)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appActivationTick &+= 1
            refreshPasteboardState()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) { _ in
            // Another Plan window may have copied or pasted: recompute "Coller" from the real pasteboard.
            refreshPasteboardState()
        }
        .sheet(item: $backgroundImport) { pending in
            BackgroundImageSheet(pending: pending) { spec in
                backgroundImport = nil
                guard let spec else { return }
                let level = backgroundLevel
                let data = pending.data
                let fileName = pending.fileName
                store.applyDocument("Image de fond") { doc in
                    try doc.setBackgroundImage(data, fileName: fileName, spec, level: level)
                }
            }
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
                    hoveredElementId: dragController.hoveredElementId,
                    toolMode: viewState.toolMode,
                    showGrid: prefs.showGrid,
                    lengthUnit: prefs.unit,
                    pieceOverrides: dragController.activePieceOverrides,
                    wallOverrides: dragController.activeWallOverrides,
                    roomOverrides: dragController.activeRoomOverrides,
                    labelOverrides: dragController.activeLabelOverrides,
                    dimensionOverrides: dragController.activeDimensionOverrides,
                    dynamicDistances: dragController.dynamicDistances,
                    overlayPreview: combinedOverlayPreview,
                    pieceImages: viewState.pieceImages,
                    background: viewState.background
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
                lastCanvasMousePoint = point
                switch viewState.toolMode {
                case .select:
                    let result = dragController.handleMouseDown(
                        screenPoint: point,
                        clickCount: clickCount,
                        shiftPressed: shift,
                        commandPressed: cmd,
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
                        scene: viewState.scene,
                        store: store
                    )
                }
            },
            onMouseUp: { _ in
                if viewState.toolMode == .select {
                    dragController.handleMouseUp(scene: viewState.scene, store: store)
                }
            },
            onMouseMoved: { point, cmd in
                lastCanvasMousePoint = point
                if viewState.toolMode == .select {
                    dragController.updateHover(
                        screenPoint: point,
                        viewport: viewState.viewport,
                        scene: viewState.scene,
                        selection: store.selection
                    )
                } else {
                    dragController.clearHover()
                }
                drawingController.handleMouseMoved(
                    screenPoint: point,
                    commandPressed: cmd,
                    mode: viewState.toolMode,
                    viewport: viewState.viewport,
                    scene: viewState.scene
                )
            },
            onMouseExited: {
                dragController.clearHover()
            },
            onFlagsChanged: { shift, option, cmd in
                if viewState.toolMode == .select {
                    dragController.handleModifierFlagsChanged(
                        shiftPressed: shift,
                        optionPressed: option,
                        commandPressed: cmd,
                        viewport: viewState.viewport,
                        scene: viewState.scene,
                        store: store
                    )
                } else if drawingController.hasActiveTrace,
                          let lastPoint = lastCanvasMousePoint {
                    // Cmd pressé/relâché sans bouger : l'aimantation de l'aperçu est recalculée à la même position.
                    drawingController.handleMouseMoved(
                        screenPoint: lastPoint,
                        commandPressed: cmd,
                        mode: viewState.toolMode,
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
                    return
                }
                if drawingController.hasActiveTrace {
                    drawingController.handleEscape()
                    return
                }
                if viewState.toolMode != .select {
                    viewState.toolMode = .select
                    return
                }
                store.selection = []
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
            onGroup: {
                guard dragController.canGroupSelection(selection: store.selection, scene: viewState.scene) else {
                    return false
                }
                dragController.groupSelection(scene: viewState.scene, store: store)
                return true
            },
            onUngroup: {
                guard dragController.canUngroupSelection(selection: store.selection, scene: viewState.scene) else {
                    return false
                }
                dragController.ungroupSelection(scene: viewState.scene, store: store)
                return true
            },
            onZoomIn: {
                zoomFromCenter(by: 1.25)
            },
            onZoomOut: {
                zoomFromCenter(by: 1.0 / 1.25)
            },
            onZoomToFit: {
                viewState.fitToPlan(size: viewState.canvasSize)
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
            },
            onCatalogDrag: { id, point in
                updateCatalogGhost(id: id, screenPoint: point)
            },
            onCatalogDrop: { id, point in
                dropCatalogPiece(id: id, screenPoint: point)
            }
        )
    }

    // MARK: - Background image

    /// Level that receives the background image: the selected level when the home has levels.
    private var backgroundLevel: String? {
        viewState.scene.levels.isEmpty ? nil : viewState.selectedLevelId
    }

    private func chooseBackgroundImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .gif, .bmp, .heic]
        panel.allowsMultipleSelection = false
        panel.message = "Choisis l'image du plan (scan, photo, capture)"
        guard panel.runModal() == .OK, let url = panel.url,
              let data = try? Data(contentsOf: url), let image = NSImage(data: data) else { return }
        backgroundImport = PendingBackgroundImage(data: data, fileName: url.lastPathComponent, image: image)
    }

    // MARK: - Furniture catalog

    /// Where a catalog piece goes when dropped at `world`: magnetism against walls and other pieces
    /// (a door or window dropped on a wall takes its direction and thickness), Cmd inverts the magnetism.
    private func catalogPlacement(_ piece: CatalogPiece, at world: PlanPoint) -> (center: PlanPoint, angle: Double, depth: Double?) {
        let magnetismActive = prefs.magnetism != NSEvent.modifierFlags.contains(.command)
        let settings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewState.viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )
        let isDoor = piece.kind == .doorOrWindow
        let footprint = PieceFootprint(id: "catalog-drop", center: world, width: piece.width, depth: piece.depth,
                                       angle: 0, isDoorOrWindow: isDoor)
        let others = viewState.scene.pieces.map {
            PieceFootprint(id: $0.id, center: PlanPoint(x: $0.x, y: $0.y), width: $0.width, depth: $0.depth,
                           angle: $0.angle, isDoorOrWindow: $0.kind == .doorOrWindow)
        }
        let snap = PlanSnapping.snapPiece(footprint, proposedCenter: world, walls: viewState.scene.wallInputs,
                                          others: others, settings: settings)
        return (snap.center, snap.angle, snap.depth)
    }

    private func updateCatalogGhost(id: String?, screenPoint: CGPoint) {
        guard let id, let piece = CatalogStore.shared.piece(id) else {
            catalogGhost = nil
            viewState.pieceImages["catalog-ghost"] = nil
            return
        }
        if catalogGhost == nil {
            viewState.pieceImages["catalog-ghost"] = CatalogStore.shared.icon(for: piece)
        }
        let world = viewState.viewport.worldPoint(for: screenPoint)
        let placement = catalogPlacement(piece, at: world)
        catalogGhost = HomePiece(
            previewId: "catalog-ghost", kind: piece.homeKind, name: piece.name.fr,
            x: placement.center.x, y: placement.center.y, angle: placement.angle,
            width: piece.width, depth: placement.depth ?? piece.depth, height: piece.height,
            elevation: piece.elevation, level: viewState.selectedLevelId
        )
    }

    private func dropCatalogPiece(id: String, screenPoint: CGPoint) -> Bool {
        catalogGhost = nil
        guard let piece = CatalogStore.shared.piece(id) else { return false }
        let world = viewState.viewport.worldPoint(for: screenPoint)
        let placement = catalogPlacement(piece, at: world)
        let level = viewState.selectedLevelId
        Task {
            await CatalogStore.shared.place(piece, in: store, x: placement.center.x, y: placement.center.y,
                                            angle: placement.angle, depth: placement.depth, level: level)
        }
        return true
    }

    /// Double click / "Ajouter au plan": center of the selected room, else center of what the window shows.
    private func addCatalogPiece(_ piece: CatalogPiece) {
        var world: PlanPoint
        if let room = viewState.scene.rooms.first(where: { store.selection.contains($0.id) }), room.points.count >= 3 {
            world = FurniturePlacement.centroid(of: room.points)
        } else if viewState.canvasSize.width > 10 {
            world = viewState.viewport.worldPoint(
                for: CGPoint(x: viewState.canvasSize.width / 2, y: viewState.canvasSize.height / 2))
        } else {
            let target = FurniturePlacement.targetPosition(snapshot: store.snapshot, selection: store.selection)
            world = PlanPoint(x: target.x, y: target.y)
        }
        let placement = catalogPlacement(piece, at: world)
        let level = viewState.selectedLevelId
        Task {
            await CatalogStore.shared.place(piece, in: store, x: placement.center.x, y: placement.center.y,
                                            angle: placement.angle, depth: placement.depth, level: level)
        }
    }

    private var editableRecipePieceId: String? {
        guard store.selection.count == 1,
              let pieceId = store.selection.first,
              viewState.scene.pieces.contains(where: { $0.id == pieceId }),
              (try? FurnitureBaking.recipe(pieceId: pieceId, in: store.document)) != nil else {
            return nil
        }
        return pieceId
    }

    /// True when the selection contains furniture pieces or groups (the only elements that can turn).
    private var selectionHasFurniture: Bool {
        dragController.selectionContainsFurniture(
            selection: store.selection,
            scene: viewState.scene,
            home: store.document.home
        )
    }

    private var currentPlanActions: PlanCommandActions {
        _ = pasteboardChangeCount
        _ = appActivationTick
        let recipeId = editableRecipePieceId
        let singleEditable: PlanEditableElement? = store.selection.count == 1
            ? store.selection.first.flatMap { dragController.editableElement(for: $0, in: viewState.scene) }
            : nil
        let hasFurniture = selectionHasFurniture

        return PlanCommandActions(
            currentTool: viewState.toolMode.rawValue,
            setTool: { raw in
                if let mode = PlanToolMode(rawValue: raw) {
                    setToolMode(mode)
                }
            },
            selectionCount: store.selection.count,
            // Read after the tick so SwiftUI re-evaluates the menu state when the pasteboard changes.
            canPaste: dragController.canPasteFromPasteboard(),
            canGroup: dragController.canGroupSelection(selection: store.selection, scene: viewState.scene),
            canUngroup: dragController.canUngroupSelection(selection: store.selection, scene: viewState.scene),
            canEditRecipe: recipeId != nil,
            canModify: singleEditable != nil,
            canRotate: hasFurniture,
            cut: { dragController.cutSelection(store: store) },
            copy: { _ = dragController.copySelection(store: store) },
            paste: { dragController.pasteFromPasteboard(store: store, scene: viewState.scene) },
            duplicate: { dragController.duplicateSelection(store: store) },
            delete: { dragController.deleteSelection(store: store) },
            selectAll: { dragController.selectAllInCurrentLevel(scene: viewState.scene, store: store) },
            group: { dragController.groupSelection(scene: viewState.scene, store: store) },
            ungroup: { dragController.ungroupSelection(scene: viewState.scene, store: store) },
            rotate90: { _ = dragController.rotateSelection90Degrees(scene: viewState.scene, store: store) },
            modify: {
                if let singleEditable {
                    viewState.editingElement = singleEditable
                }
            },
            editRecipe: {
                if let recipeId {
                    openWindow(
                        id: RoomcraftWindowKind.furniture.rawValue,
                        value: WindowTarget(storeId: store.id, pieceId: recipeId)
                    )
                }
            },
            zoomIn: { zoomFromCenter(by: 1.25) },
            zoomOut: { zoomFromCenter(by: 1.0 / 1.25) },
            zoomToFit: { viewState.fitToPlan(size: viewState.canvasSize) }
        )
    }

    private func updateAutoScrollLoop(active: Bool) {
        autoScrollTask?.cancel()
        autoScrollTask = nil
        guard active else { return }
        autoScrollTask = Task { @MainActor in
            while !Task.isCancelled && dragController.needsAutoScrollTimer {
                let panned = dragController.performAutoScrollStep(
                    viewport: &viewState.viewport,
                    canvasSize: viewState.canvasSize,
                    scene: viewState.scene,
                    store: store
                )
                if panned {
                    viewState.hasUserAdjustedViewport = true
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    /// Another window (e.g. the 3D context menu "Modifier...") asked the Plan window to edit this element: bring the
    /// Plan window forward, select the element, open its "Modifier" sheet and clear the request.
    private func handleEditRequest(_ id: String?) {
        guard let id else { return }
        store.editRequest = nil
        if let planWindow = AppCoordinator.shared.window(for: store.id, kind: .plan) {
            planWindow.makeKeyAndOrderFront(nil)
        }
        store.selection = [id]
        guard let editable = dragController.editableElement(for: id, in: viewState.scene) else { return }
        viewState.editingElement = editable
    }

    /// Id of the label (text) or dimension line (cote) under the click, or nil. The plan hit-test already returns
    /// them before walls and rooms when the click is on their text or their thin line (4 px).
    private func hitLabelOrDimensionLine(worldPoint: PlanPoint) -> String? {
        guard let id = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: viewState.scene,
            scale: viewState.viewport.scale,
            pieceOverrides: dragController.activePieceOverrides,
            wallOverrides: dragController.activeWallOverrides,
            roomOverrides: dragController.activeRoomOverrides,
            labelOverrides: dragController.activeLabelOverrides,
            dimensionOverrides: dragController.activeDimensionOverrides,
            selectedIds: []
        ) else { return nil }
        guard dragController.editableElement(for: id, in: viewState.scene) != nil else { return nil }
        let isLabel = viewState.scene.labels.contains { $0.id == id }
        let isDimension = viewState.scene.dimensionLines.contains { $0.id == id }
        return isLabel || isDimension ? id : nil
    }

    /// Checks NSPasteboard.changeCount every 0.5 s so the menu availability follows the real clipboard.
    private func startPasteboardWatch() {
        pasteboardWatchTask?.cancel()
        pasteboardWatchTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                refreshPasteboardState()
            }
        }
    }

    private func refreshPasteboardState() {
        let count = NSPasteboard.general.changeCount
        if count != pasteboardChangeCount {
            pasteboardChangeCount = count
        }
    }

    private func setToolMode(_ mode: PlanToolMode) {
        guard viewState.toolMode != mode else { return }
        if dragController.isInteractionInProgress {
            dragController.cancelActiveGesture()
        }
        dragController.clearHover()
        drawingController.resetAll()
        viewState.toolMode = mode
    }

    private func cursor(for handle: PlanHandleKind) -> NSCursor {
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
            if dragController.isMarqueeDragging {
                return .crosshair
            }
            if let activeHandle = dragController.armedHandle, isDragging {
                return cursor(for: activeHandle)
            }
            if dragController.isElementDragging && isDragging {
                return .closedHand
            }
            if let handle = PlanGeometryMath.hitTestHandle(
                screenPoint: point,
                selection: store.selection,
                scene: viewState.scene,
                viewport: viewState.viewport,
                pieceOverrides: dragController.activePieceOverrides,
                wallOverrides: dragController.activeWallOverrides,
                roomOverrides: dragController.activeRoomOverrides
            ) {
                return cursor(for: handle)
            }
            let worldPoint = viewState.viewport.worldPoint(for: point)
            if PlanGeometryMath.hitTest(
                worldPoint: worldPoint,
                scene: viewState.scene,
                scale: viewState.viewport.scale,
                pieceOverrides: dragController.activePieceOverrides,
                wallOverrides: dragController.activeWallOverrides,
                roomOverrides: dragController.activeRoomOverrides,
                labelOverrides: dragController.activeLabelOverrides,
                dimensionOverrides: dragController.activeDimensionOverrides,
                selectedIds: store.selection
            ) != nil {
                return .openHand
            }
            return .arrow
        }
    }

    private func buildContextMenu(at screenPoint: CGPoint) -> NSMenu? {
        let worldPoint = viewState.viewport.worldPoint(for: screenPoint)
        let hitId = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: viewState.scene,
            scale: viewState.viewport.scale,
            pieceOverrides: dragController.activePieceOverrides,
            wallOverrides: dragController.activeWallOverrides,
            roomOverrides: dragController.activeRoomOverrides,
            labelOverrides: dragController.activeLabelOverrides,
            dimensionOverrides: dragController.activeDimensionOverrides,
            selectedIds: store.selection
        )

        // A label or a dimension line gets its own "Modifier..." (label / cote sheet), with the same clipboard items.
        let hitLabelId = hitLabelOrDimensionLine(worldPoint: worldPoint)

        if let hitId {
            if !store.selection.contains(hitId) {
                store.selection = [hitId]
            }
        } else {
            store.selection = []
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        func addItem(_ title: String, enabled: Bool = true, action: @escaping @MainActor () -> Void) {
            let box = MenuActionBox(action)
            let item = NSMenuItem(title: title, action: #selector(MenuActionBox.invoke(_:)), keyEquivalent: "")
            item.target = box
            item.representedObject = box
            item.isEnabled = enabled
            menu.addItem(item)
        }

        let canPaste = dragController.canPasteFromPasteboard()

        if let hitLabelId,
           let editable = dragController.editableElement(for: hitLabelId, in: viewState.scene) {
            addItem("Modifier...", enabled: true) {
                viewState.editingElement = editable
            }

            menu.addItem(.separator())

            addItem("Couper", enabled: true) {
                dragController.cutSelection(store: store)
            }
            addItem("Copier", enabled: true) {
                _ = dragController.copySelection(store: store)
            }
            addItem("Coller", enabled: canPaste) {
                dragController.pasteFromPasteboard(store: store, scene: viewState.scene)
            }
            addItem("Dupliquer", enabled: true) {
                dragController.duplicateSelection(store: store)
            }
            addItem("Supprimer", enabled: true) {
                dragController.deleteSelection(store: store)
            }
            return menu
        }

        if hitId != nil {
            let singleEditable: PlanEditableElement? = store.selection.count == 1
                ? store.selection.first.flatMap { dragController.editableElement(for: $0, in: viewState.scene) }
                : nil
            let hasSelection = !store.selection.isEmpty
            let canGroup = dragController.canGroupSelection(selection: store.selection, scene: viewState.scene)
            let canUngroup = dragController.canUngroupSelection(selection: store.selection, scene: viewState.scene)
            let hasSelectedPieceOrGroup = selectionHasFurniture
            let recipePieceId = editableRecipePieceId

            addItem("Modifier...", enabled: singleEditable != nil) {
                if let singleEditable {
                    viewState.editingElement = singleEditable
                }
            }

            menu.addItem(.separator())

            addItem("Couper", enabled: hasSelection) {
                dragController.cutSelection(store: store)
            }
            addItem("Copier", enabled: hasSelection) {
                _ = dragController.copySelection(store: store)
            }
            addItem("Coller", enabled: canPaste) {
                dragController.pasteFromPasteboard(store: store, scene: viewState.scene)
            }
            addItem("Dupliquer", enabled: hasSelection) {
                dragController.duplicateSelection(store: store)
            }
            addItem("Supprimer", enabled: hasSelection) {
                dragController.deleteSelection(store: store)
            }

            menu.addItem(.separator())

            addItem("Grouper", enabled: canGroup) {
                dragController.groupSelection(scene: viewState.scene, store: store)
            }
            addItem("Dissocier", enabled: canUngroup) {
                dragController.ungroupSelection(scene: viewState.scene, store: store)
            }

            menu.addItem(.separator())

            addItem("Pivoter de 90°", enabled: hasSelectedPieceOrGroup) {
                _ = dragController.rotateSelection90Degrees(scene: viewState.scene, store: store)
            }
            addItem("Modifier ce meuble", enabled: recipePieceId != nil) {
                if let recipePieceId {
                    openWindow(
                        id: RoomcraftWindowKind.furniture.rawValue,
                        value: WindowTarget(storeId: store.id, pieceId: recipePieceId)
                    )
                }
            }
            addItem("Afficher dans la vue 3D", enabled: true) {
                openWindow(
                    id: RoomcraftWindowKind.orbit.rawValue,
                    value: WindowTarget(storeId: store.id)
                )
            }
        } else {
            let hasAnyElement = !viewState.scene.walls.isEmpty
                || !viewState.scene.rooms.isEmpty
                || !viewState.scene.pieces.isEmpty
                || !viewState.scene.labels.isEmpty
                || !viewState.scene.dimensionLines.isEmpty

            addItem("Coller", enabled: canPaste) {
                dragController.pasteFromPasteboard(store: store, scene: viewState.scene)
            }
            addItem("Tout sélectionner", enabled: hasAnyElement) {
                dragController.selectAllInCurrentLevel(scene: viewState.scene, store: store)
            }
            addItem("Ajuster la vue", enabled: true) {
                viewState.fitToPlan(size: viewState.canvasSize)
            }

            menu.addItem(.separator())

            addItem("Créer des murs", enabled: true) {
                setToolMode(.wall)
            }
            addItem("Créer des pièces", enabled: true) {
                setToolMode(.room)
            }
            addItem("Créer des cotes", enabled: true) {
                setToolMode(.dimension)
            }
            addItem("Créer des textes", enabled: true) {
                setToolMode(.text)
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
            viewState.rebuildScene(from: store.snapshot, homeXML: store.document.home, archive: store.document.archive)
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
            let currentScene = LevelSceneData.build(
                from: store.snapshot,
                homeXML: store.document.home,
                selectedLevelId: currentLevel
            )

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
                hoveredElementId: nil,
                toolMode: .select,
                showGrid: AppPreferences.shared.showGrid,
                lengthUnit: AppPreferences.shared.unit,
                pieceOverrides: [:],
                wallOverrides: [:],
                roomOverrides: [:],
                labelOverrides: [:],
                dimensionOverrides: [:],
                dynamicDistances: nil,
                overlayPreview: PlanOverlayPreview(),
                pieceImages: viewState?.pieceImages ?? [:],
                background: viewState?.background
            )
            .frame(width: renderSize.width, height: renderSize.height)

            let renderer = ImageRenderer(content: canvas)
            renderer.scale = 1.0
            return renderer.nsImage
        }
    }
}
#endif
