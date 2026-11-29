#if os(macOS)
import AppKit
import QuartzCore
import RoomcraftCore
import SceneKit
import SwiftUI
import simd

/// 3D navigation view synchronized with HomeStore (Aerial, Top, Front, and First-Person Walk).
struct Orbit3DView: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var prefs = AppPreferences.shared
    @Environment(\.openWindow) private var openWindow

    @State private var mode: View3DMode = .aerial
    @State private var showCeilings = false
    @State private var selectedLevelId: String? = nil
    @StateObject private var bridge = Orbit3DBridge()

    @State private var showSaveViewpointSheet = false
    @State private var newViewpointName = ""

    private var sortedLevels: [HomeLevel] {
        store.snapshot.levels.sorted {
            if $0.elevationIndex != $1.elevationIndex {
                return $0.elevationIndex < $1.elevationIndex
            }
            return $0.elevation < $1.elevation
        }
    }

    private var storedCameras: [StoredCamera] {
        StoredCamera.readAll(from: store.document.home)
    }

    var body: some View {
        ZStack {
            OrbitSCNRepresentable(
                store: store,
                prefs: prefs,
                mode: $mode,
                showCeilings: showCeilings,
                selectedLevelId: selectedLevelId,
                bridge: bridge
            )

            if mode == .walk {
                WalkHUDOverlay(hudState: bridge.walkController.hudState)
            }
        }
        .frame(minWidth: 800, minHeight: 600)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Picker("Mode", selection: $mode) {
                    ForEach(View3DMode.allCases) { viewMode in
                        Text(viewMode.title).tag(viewMode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minWidth: 260)

                if sortedLevels.count > 1 {
                    Picker("Niveau", selection: $selectedLevelId) {
                        Text("Tous les niveaux").tag(String?.none)
                        ForEach(Array(sortedLevels.enumerated()), id: \.element.id) { index, level in
                            Text(level.name.isEmpty ? "Niveau \(index + 1)" : level.name)
                                .tag(Optional(level.id))
                        }
                    }
                    .frame(minWidth: 140)
                }

                Toggle("Plafonds", isOn: $showCeilings)
                    .toggleStyle(.button)

                Menu("Points de vue") {
                    Button("Enregistrer ce point de vue…") {
                        newViewpointName = "Point de vue \(storedCameras.count + 1)"
                        showSaveViewpointSheet = true
                    }

                    Divider()

                    if storedCameras.isEmpty {
                        Text("Aucun point de vue enregistré")
                    } else {
                        ForEach(storedCameras) { cam in
                            Button(cam.name) {
                                goToStoredCamera(cam)
                            }
                        }

                        Divider()

                        Menu("Supprimer") {
                            ForEach(storedCameras) { cam in
                                Button(cam.name, role: .destructive) {
                                    deleteStoredCamera(cam)
                                }
                            }
                        }
                    }
                }

                Button("Promenade") {
                    openWindow(
                        id: RoomcraftWindowKind.walk.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }
            }
        }
        .sheet(isPresented: $showSaveViewpointSheet) {
            SaveViewpointSheet(
                name: $newViewpointName,
                onSave: { trimmedName in
                    bridge.saveCurrentViewpoint(named: trimmedName, in: store)
                }
            )
        }
        .onChange(of: store.snapshot.levels) { _, newLevels in
            if let current = selectedLevelId, !newLevels.contains(where: { $0.id == current }) {
                selectedLevelId = nil
            }
        }
    }

    private func goToStoredCamera(_ cam: StoredCamera) {
        if mode != .aerial {
            bridge.pendingStoredCamera = cam
            mode = .aerial
        } else {
            bridge.goToStoredCamera(cam)
        }
    }

    private func deleteStoredCamera(_ cam: StoredCamera) {
        let id = cam.id
        let name = cam.name
        store.apply("Supprimer le point de vue \(name)") { doc in
            StoredCamera.remove(id: id, name: name, from: &doc)
        }
    }
}

private struct SaveViewpointSheet: View {
    @Binding var name: String
    let onSave: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enregistrer ce point de vue")
                .font(.headline)

            TextField("Nom du point de vue", text: $name)
                .textFieldStyle(.roundedBorder)
                .frame(minWidth: 280)
                .onSubmit {
                    submitIfValid()
                }

            HStack {
                Spacer()
                Button("Annuler") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Enregistrer") {
                    submitIfValid()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(trimmedName.isEmpty)
            }
        }
        .padding(20)
    }

    private func submitIfValid() {
        let finalName = trimmedName
        guard !finalName.isEmpty else { return }
        onSave(finalName)
        dismiss()
    }
}

@MainActor
private final class Orbit3DBridge: ObservableObject {
    let cameraController = OrbitCameraController()
    let walkController = WalkController()
    var pendingStoredCamera: StoredCamera?
    weak var scnView: OrbitSCNView?

    func saveCurrentViewpoint(named name: String, in store: HomeStore) {
        let viewSize = scnView?.bounds.size ?? CGSize(width: 800, height: 600)
        guard let cam = cameraController.currentStoredCameraState(name: name, viewSize: viewSize) else {
            return
        }
        store.apply("Enregistrer le point de vue \(name)") { doc in
            StoredCamera.insert(cam, into: &doc)
        }
    }

    func goToStoredCamera(_ cam: StoredCamera) {
        let viewSize = scnView?.bounds.size ?? CGSize(width: 800, height: 600)
        cameraController.applyStoredCamera(cam, viewSize: viewSize, animated: true)
    }
}

private final class OrbitSCNView: SCNView {
    let walkInput = WalkInputHandler()
    var activeMode: View3DMode = .aerial

    var onModeShortcut: (@MainActor (View3DMode) -> Void)?
    var onOrbitDrag: (@MainActor (Double, Double) -> Void)?
    var onPanDrag: (@MainActor (Double, Double, CGSize) -> Void)?
    var onZoomFactor: (@MainActor (Double) -> Void)?
    var onRotateDegrees: (@MainActor (Double) -> Void)?
    var onClick: (@MainActor (CGPoint, Bool) -> Void)?
    var onDoubleClick: (@MainActor (CGPoint) -> Void)?

    private var mouseDownLocation: CGPoint?
    private var didDrag = false

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool { true }

    override func resignFirstResponder() -> Bool {
        walkInput.releaseMouseCapture()
        walkInput.clearMovementKeys()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            walkInput.detach(from: self)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        walkInput.attach(to: self, window: window)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        walkInput.updateTrackingArea(in: self)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if activeMode == .walk {
            walkInput.handleMouseDown(in: self)
            return
        }
        mouseDownLocation = event.locationInWindow
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleMouseDeltaEvent(event)
            return
        }
        if let start = mouseDownLocation {
            let cur = event.locationInWindow
            if hypot(cur.x - start.x, cur.y - start.y) >= 4.0 {
                didDrag = true
            }
        }
        let dx = Double(event.deltaX)
        let dy = Double(event.deltaY)
        switch activeMode {
        case .aerial:
            if event.modifierFlags.contains(.option) {
                onPanDrag?(dx, dy, bounds.size)
            } else {
                onOrbitDrag?(dx, dy)
            }
        case .top, .front:
            onPanDrag?(dx, dy, bounds.size)
        case .walk:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if activeMode == .walk {
            return
        }
        let wasDrag = didDrag
        mouseDownLocation = nil
        didDrag = false
        guard !wasDrag else { return }

        let viewPoint = convert(event.locationInWindow, from: nil)
        if event.clickCount >= 2 {
            onDoubleClick?(viewPoint)
        } else {
            let shift = event.modifierFlags.contains(.shift)
            onClick?(viewPoint, shift)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if activeMode == .walk {
            return
        }
        mouseDownLocation = event.locationInWindow
        didDrag = false
    }

    override func rightMouseDragged(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleMouseDeltaEvent(event)
            return
        }
        didDrag = true
        onPanDrag?(Double(event.deltaX), Double(event.deltaY), bounds.size)
    }

    override func otherMouseDragged(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleMouseDeltaEvent(event)
            return
        }
        didDrag = true
        onPanDrag?(Double(event.deltaX), Double(event.deltaY), bounds.size)
    }

    override func mouseMoved(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleMouseDeltaEvent(event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleScrollWheel(event)
            return
        }

        if event.hasPreciseScrollingDeltas {
            let dx = Double(event.scrollingDeltaX)
            let dy = Double(event.scrollingDeltaY)
            switch activeMode {
            case .aerial:
                if event.modifierFlags.contains(.shift) {
                    onPanDrag?(dx, dy, bounds.size)
                } else {
                    onOrbitDrag?(dx, dy)
                }
            case .top, .front:
                onPanDrag?(dx, dy, bounds.size)
            case .walk:
                break
            }
        } else {
            let factor = exp(Double(event.scrollingDeltaY) * 0.08)
            onZoomFactor?(factor)
        }
    }

    override func magnify(with event: NSEvent) {
        guard activeMode != .walk else { return }
        let factor = max(0.2, 1.0 + Double(event.magnification))
        onZoomFactor?(factor)
    }

    override func rotate(with event: NSEvent) {
        guard activeMode == .aerial else { return }
        onRotateDegrees?(Double(event.rotation))
    }

    override func keyDown(with event: NSEvent) {
        if let shortcutMode = modeForShortcutEvent(event) {
            onModeShortcut?(shortcutMode)
            return
        }

        if activeMode == .walk {
            if !walkInput.handleKeyDown(event) {
                super.keyDown(with: event)
            }
            return
        }

        switch event.keyCode {
        case 123: // Left arrow
            if activeMode == .aerial {
                onOrbitDrag?(18.0, 0)
            } else {
                onPanDrag?(24.0, 0, bounds.size)
            }
            return
        case 124: // Right arrow
            if activeMode == .aerial {
                onOrbitDrag?(-18.0, 0)
            } else {
                onPanDrag?(-24.0, 0, bounds.size)
            }
            return
        case 125: // Down arrow
            if activeMode == .aerial {
                onOrbitDrag?(0, -18.0)
            } else {
                onPanDrag?(0, -24.0, bounds.size)
            }
            return
        case 126: // Up arrow
            if activeMode == .aerial {
                onOrbitDrag?(0, 18.0)
            } else {
                onPanDrag?(0, 24.0, bounds.size)
            }
            return
        default:
            break
        }

        if isZoomInEvent(event) {
            onZoomFactor?(1.18)
            return
        }
        if isZoomOutEvent(event) {
            onZoomFactor?(1.0 / 1.18)
            return
        }

        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleKeyUp(event)
        } else {
            super.keyUp(with: event)
        }
    }

    override func flagsChanged(with event: NSEvent) {
        if activeMode == .walk {
            walkInput.handleFlagsChanged(event)
        } else {
            super.flagsChanged(with: event)
        }
    }

    private func modeForShortcutEvent(_ event: NSEvent) -> View3DMode? {
        let disallowed: NSEvent.ModifierFlags = [.command, .control, .option]
        guard event.modifierFlags.intersection(disallowed).isEmpty else { return nil }

        switch event.keyCode {
        case 18, 83: return .aerial
        case 19, 84: return .top
        case 20, 85: return .front
        case 21, 86: return .walk
        default: break
        }
        switch event.charactersIgnoringModifiers {
        case "1": return .aerial
        case "2": return .top
        case "3": return .front
        case "4": return .walk
        default: return nil
        }
    }

    private func isZoomInEvent(_ event: NSEvent) -> Bool {
        if event.keyCode == 69 { return true } // Numpad +
        if event.characters?.contains("+") == true { return true }
        if event.charactersIgnoringModifiers == "=" { return true }
        return false
    }

    private func isZoomOutEvent(_ event: NSEvent) -> Bool {
        if event.keyCode == 78 { return true } // Numpad -
        if event.characters?.contains("-") == true { return true }
        return false
    }
}

private struct OrbitSCNRepresentable: NSViewRepresentable {
    @ObservedObject var store: HomeStore
    @ObservedObject var prefs: AppPreferences
    @Binding var mode: View3DMode
    var showCeilings: Bool
    var selectedLevelId: String?
    let bridge: Orbit3DBridge

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, prefs: prefs, bridge: bridge, modeBinding: $mode)
    }

    func makeNSView(context: Context) -> OrbitSCNView {
        let scnView = OrbitSCNView(frame: .zero, options: nil)
        scnView.allowsCameraControl = false
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X

        let scene = SCNScene()
        scene.background.contents = SceneKitBridge.skyGradientImage()

        let orbitCameraNode = SCNNode()
        orbitCameraNode.name = "orbitCamera"
        let orbitCamera = SCNCamera()
        orbitCamera.fieldOfView = OrbitCameraController.aerialFOV
        orbitCamera.zNear = 5
        orbitCamera.zFar = 100_000
        orbitCamera.automaticallyAdjustsZRange = true
        orbitCameraNode.camera = orbitCamera
        orbitCameraNode.position = SCNVector3(600, 500, 600)
        orbitCameraNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(orbitCameraNode)

        let walkYawNode = SCNNode()
        walkYawNode.name = "walkYaw"
        let walkCameraNode = SCNNode()
        walkCameraNode.name = "walkCamera"
        let walkCamera = SCNCamera()
        walkCamera.fieldOfView = 65
        walkCamera.zNear = 5
        walkCamera.zFar = 100_000
        walkCamera.automaticallyAdjustsZRange = true
        walkCameraNode.camera = walkCamera
        walkYawNode.addChildNode(walkCameraNode)
        scene.rootNode.addChildNode(walkYawNode)

        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.intensity = 400
        ambientLight.color = NSColor.white
        let ambientNode = SCNNode()
        ambientNode.light = ambientLight
        scene.rootNode.addChildNode(ambientNode)

        let directionalLight = SCNLight()
        directionalLight.type = .directional
        directionalLight.intensity = 800
        directionalLight.color = NSColor.white
        directionalLight.castsShadow = true
        directionalLight.shadowMode = .deferred
        directionalLight.shadowRadius = 4
        directionalLight.shadowSampleCount = 8
        directionalLight.shadowColor = NSColor.black.withAlphaComponent(0.35)
        directionalLight.automaticallyAdjustsShadowProjection = true
        directionalLight.maximumShadowDistance = 25_000
        let directionalNode = SCNNode()
        directionalNode.light = directionalLight
        directionalNode.position = SCNVector3(800, 1400, 600)
        directionalNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(directionalNode)

        let floorNode = SceneKitBridge.makeFloorNode(elevation: 0)
        scene.rootNode.addChildNode(floorNode)

        let contentHost = SCNNode()
        contentHost.name = "contentHost"
        scene.rootNode.addChildNode(contentHost)

        scnView.scene = scene
        scnView.pointOfView = orbitCameraNode

        let coordinator = context.coordinator
        coordinator.scnView = scnView
        coordinator.orbitCameraNode = orbitCameraNode
        coordinator.walkYawNode = walkYawNode
        coordinator.walkCameraNode = walkCameraNode
        coordinator.floorNode = floorNode
        coordinator.directionalNode = directionalNode
        coordinator.contentHost = contentHost

        bridge.scnView = scnView
        bridge.cameraController.scnView = scnView
        bridge.cameraController.cameraNode = orbitCameraNode
        bridge.cameraController.directionalNode = directionalNode

        let walk = bridge.walkController
        walk.scnView = scnView
        walk.syncPreferences(prefs)
        walk.bind(to: scnView.walkInput)
        _ = walk.makeRenderDelegate()

        scnView.activeMode = mode
        scnView.onModeShortcut = { [weak coordinator] newMode in
            coordinator?.setModeFromView(newMode)
        }
        scnView.onOrbitDrag = { [weak coordinator] dx, dy in
            coordinator?.handleOrbitDrag(dx: dx, dy: dy)
        }
        scnView.onPanDrag = { [weak coordinator] dx, dy, size in
            coordinator?.handlePanDrag(dx: dx, dy: dy, viewSize: size)
        }
        scnView.onZoomFactor = { [weak coordinator] factor in
            coordinator?.handleZoom(factor: factor)
        }
        scnView.onRotateDegrees = { [weak coordinator] degrees in
            coordinator?.handleRotate(degrees: degrees)
        }
        scnView.onClick = { [weak coordinator] point, shift in
            coordinator?.handleClick(at: point, additive: shift)
        }
        scnView.onDoubleClick = { [weak coordinator] point in
            coordinator?.handleDoubleClick(at: point)
        }

        store.snapshotProviders[.orbit] = SceneKitBridge.snapshotProvider(for: scnView)

        coordinator.syncDisplayOptions(
            mode: mode,
            showCeilings: showCeilings,
            selectedLevelId: selectedLevelId,
            selection: store.selection,
            prefs: prefs
        )
        coordinator.scheduleRebuild(
            document: store.document,
            snapshot: store.snapshot,
            revision: store.revision,
            levelId: selectedLevelId
        )

        return scnView
    }

    func updateNSView(_ scnView: OrbitSCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.store = store
        coordinator.prefs = prefs
        coordinator.modeBinding = $mode
        bridge.scnView = scnView
        store.snapshotProviders[.orbit] = SceneKitBridge.snapshotProvider(for: scnView)

        let levelChanged = coordinator.lastBuildLevelId != selectedLevelId
        if coordinator.lastScheduledRevision != store.revision || levelChanged {
            coordinator.scheduleRebuild(
                document: store.document,
                snapshot: store.snapshot,
                revision: store.revision,
                levelId: selectedLevelId,
                resetWalkSpawn: levelChanged
            )
        }
        coordinator.syncDisplayOptions(
            mode: mode,
            showCeilings: showCeilings,
            selectedLevelId: selectedLevelId,
            selection: store.selection,
            prefs: prefs
        )
    }

    static func dismantleNSView(_ scnView: OrbitSCNView, coordinator: Coordinator) {
        scnView.walkInput.releaseMouseCapture()
        scnView.isPlaying = false
        scnView.delegate = nil
        coordinator.cancelBuild()
        if coordinator.store.snapshotProviders[.orbit] != nil {
            coordinator.store.snapshotProviders[.orbit] = nil
        }
    }

    @MainActor
    final class Coordinator {
        var store: HomeStore
        var prefs: AppPreferences
        let bridge: Orbit3DBridge
        var modeBinding: Binding<View3DMode>

        weak var scnView: OrbitSCNView?
        var orbitCameraNode: SCNNode?
        var walkYawNode: SCNNode?
        var walkCameraNode: SCNNode?
        var floorNode: SCNNode?
        var directionalNode: SCNNode?
        var contentHost: SCNNode?

        var lastScheduledRevision: Int = -1
        var lastBuildLevelId: String? = nil
        private var buildTask: Task<Void, Never>?
        private var builtScene: BuiltScene?
        private var hasFramedCamera = false
        private var pendingResetWalkSpawn = false

        private var currentMode: View3DMode = .aerial
        private var currentShowCeilings = false
        private var currentLevelId: String?
        private var currentSelection: Set<String> = []
        private var lastCenteredSelection: Set<String> = []
        private var lastAerialCenteredPref = false
        private var transitionGeneration = 0

        init(store: HomeStore, prefs: AppPreferences, bridge: Orbit3DBridge, modeBinding: Binding<View3DMode>) {
            self.store = store
            self.prefs = prefs
            self.bridge = bridge
            self.modeBinding = modeBinding
            self.lastAerialCenteredPref = prefs.aerialCenteredOnSelection
        }

        func cancelBuild() {
            buildTask?.cancel()
            buildTask = nil
        }

        func scheduleRebuild(
            document: Sh3dDocument,
            snapshot: HomeSnapshot,
            revision: Int,
            levelId: String?,
            resetWalkSpawn: Bool = false
        ) {
            lastScheduledRevision = revision
            lastBuildLevelId = levelId
            if resetWalkSpawn {
                pendingResetWalkSpawn = true
            }
            buildTask?.cancel()
            buildTask = Task { [weak self] in
                do {
                    let payload = try await SceneKitBridge.preparePayload(document: document, snapshot: snapshot)
                    let world = await Task.detached(priority: .userInitiated) {
                        WalkCollisionWorld.build(from: snapshot, targetLevelId: levelId)
                    }.value
                    guard !Task.isCancelled, let self else { return }
                    let built = SceneKitBridge.buildScene(from: payload, snapshot: snapshot, includeOmniLights: true)
                    self.applyBuiltScene(built, world: world)
                } catch is CancellationError {
                    return
                } catch {
                    return
                }
            }
        }

        func syncDisplayOptions(
            mode: View3DMode,
            showCeilings: Bool,
            selectedLevelId: String?,
            selection: Set<String>,
            prefs: AppPreferences
        ) {
            bridge.walkController.syncPreferences(prefs)

            if currentMode != mode {
                let previous = currentMode
                currentMode = mode
                scnView?.activeMode = mode
                handleModeTransition(from: previous, to: mode)
            }

            currentShowCeilings = showCeilings
            currentLevelId = selectedLevelId

            let selectionChanged = currentSelection != selection
            let centerPrefTurnedOn = !lastAerialCenteredPref && prefs.aerialCenteredOnSelection
            currentSelection = selection
            lastAerialCenteredPref = prefs.aerialCenteredOnSelection

            applyDisplayState()

            if prefs.aerialCenteredOnSelection
                && currentMode == .aerial
                && !selection.isEmpty
                && (selectionChanged || centerPrefTurnedOn || lastCenteredSelection != selection) {
                lastCenteredSelection = selection
                if let center = selectionBoundsCenter(selection) {
                    bridge.cameraController.centerOn(worldPoint: center, mode: .aerial, animated: true)
                }
            } else if selection.isEmpty {
                lastCenteredSelection = []
            }
        }

        func setModeFromView(_ newMode: View3DMode) {
            guard modeBinding.wrappedValue != newMode else { return }
            modeBinding.wrappedValue = newMode
        }

        // MARK: - Gestures

        func handleOrbitDrag(dx: Double, dy: Double) {
            guard currentMode == .aerial else { return }
            bridge.cameraController.orbit(dx: dx, dy: dy, sensitivity: prefs.orbitSensitivity)
        }

        func handlePanDrag(dx: Double, dy: Double, viewSize: CGSize) {
            guard currentMode != .walk else { return }
            bridge.cameraController.pan(mode: currentMode, dx: dx, dy: dy, viewSize: viewSize)
        }

        func handleZoom(factor: Double) {
            guard currentMode != .walk else { return }
            bridge.cameraController.zoom(mode: currentMode, factor: factor)
        }

        func handleRotate(degrees: Double) {
            guard currentMode == .aerial else { return }
            bridge.cameraController.rotateYaw(degrees: degrees, sensitivity: prefs.orbitSensitivity)
        }

        func handleClick(at point: CGPoint, additive: Bool) {
            guard let hitElementId = hitTestElementId(at: point) else {
                if !additive {
                    store.selection = []
                }
                return
            }
            if additive {
                if store.selection.contains(hitElementId) {
                    store.selection.remove(hitElementId)
                } else {
                    store.selection.insert(hitElementId)
                }
            } else {
                store.selection = [hitElementId]
            }
        }

        func handleDoubleClick(at point: CGPoint) {
            guard let hitElementId = hitTestElementId(at: point) else { return }
            store.selection = [hitElementId]
            lastCenteredSelection = [hitElementId]
            if let center = elementBoundsCenter(hitElementId) {
                bridge.cameraController.centerOn(worldPoint: center, mode: currentMode, animated: true)
            }
        }

        // MARK: - Mode transitions (0.5 s)

        private func handleModeTransition(from previous: View3DMode, to next: View3DMode) {
            guard let scnView, let orbitCameraNode, let walkYawNode, let walkCameraNode else { return }
            transitionGeneration += 1
            let gen = transitionGeneration

            if previous == .walk && next != .walk {
                scnView.walkInput.releaseMouseCapture()
                scnView.walkInput.clearMovementKeys()
                scnView.isPlaying = false
                scnView.delegate = nil

                let liveWalkTransform = walkCameraNode.presentation.simdWorldTransform
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0
                orbitCameraNode.camera?.usesOrthographicProjection = false
                orbitCameraNode.camera?.fieldOfView = 65
                orbitCameraNode.simdTransform = liveWalkTransform
                SCNTransaction.commit()
                scnView.pointOfView = orbitCameraNode

                if next == .aerial, let pending = bridge.pendingStoredCamera {
                    bridge.pendingStoredCamera = nil
                    bridge.cameraController.applyStoredCamera(pending, viewSize: scnView.bounds.size, animated: true)
                } else {
                    bridge.cameraController.transition(from: .walk, to: next)
                }
                return
            }

            if next == .walk {
                scnView.walkInput.clearMovementKeys()
                bridge.walkController.syncPreferences(prefs)
                let (eye, forward) = bridge.walkController.simulation.currentEyeAndForward()
                let yaw = atan2(-forward.x, -forward.z)
                let pitch = asin(min(1.0, max(-1.0, forward.y)))

                let qY = simd_quatf(angle: Float(yaw), axis: SIMD3<Float>(0, 1, 0))
                let qX = simd_quatf(angle: Float(pitch), axis: SIMD3<Float>(1, 0, 0))

                if previous == .top || previous == .front {
                    SCNTransaction.begin()
                    SCNTransaction.animationDuration = 0
                    orbitCameraNode.camera?.usesOrthographicProjection = false
                    orbitCameraNode.camera?.fieldOfView = 65
                    SCNTransaction.commit()
                }

                SCNTransaction.begin()
                SCNTransaction.animationDuration = OrbitCameraController.transitionDuration
                SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                SCNTransaction.completionBlock = { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self,
                              self.transitionGeneration == gen,
                              self.currentMode == .walk,
                              let scnView = self.scnView,
                              let walkYawNode = self.walkYawNode,
                              let walkCameraNode = self.walkCameraNode else {
                            return
                        }
                        let frame = self.bridge.walkController.simulation.currentEyeAndForward()
                        let curYaw = atan2(-frame.forward.x, -frame.forward.z)
                        let curPitch = asin(min(1.0, max(-1.0, frame.forward.y)))
                        walkYawNode.position = SCNVector3(frame.eye.x, frame.eye.y, frame.eye.z)
                        walkYawNode.eulerAngles = SCNVector3(0, CGFloat(curYaw), 0)
                        walkCameraNode.eulerAngles = SCNVector3(CGFloat(curPitch), 0, 0)

                        self.bridge.walkController.simulation.resetTime()
                        scnView.pointOfView = walkCameraNode
                        scnView.delegate = self.bridge.walkController.renderDelegate
                        scnView.isPlaying = true
                    }
                }
                orbitCameraNode.camera?.usesOrthographicProjection = false
                orbitCameraNode.camera?.fieldOfView = 65
                orbitCameraNode.position = SCNVector3(eye.x, eye.y, eye.z)
                orbitCameraNode.simdOrientation = qY * qX
                SCNTransaction.commit()
                return
            }

            if next == .aerial, let pending = bridge.pendingStoredCamera {
                bridge.pendingStoredCamera = nil
                bridge.cameraController.applyStoredCamera(pending, viewSize: scnView.bounds.size, animated: true)
            } else {
                bridge.cameraController.transition(from: previous, to: next)
            }
        }

        // MARK: - Scene & selection helpers

        private func applyBuiltScene(_ built: BuiltScene, world: WalkCollisionWorld) {
            guard let contentHost else { return }
            for child in contentHost.childNodes {
                child.removeFromParentNode()
            }
            contentHost.addChildNode(built.rootNode)
            builtScene = built

            floorNode?.position.y = CGFloat(built.minFloorElevation - 0.5)

            let resetSpawn = pendingResetWalkSpawn
            pendingResetWalkSpawn = false
            bridge.walkController.applyBuiltScene(built, world: world, resetSpawn: resetSpawn)

            if let bounds = built.bounds {
                let viewSize = scnView?.bounds.size ?? CGSize(width: 800, height: 600)
                if !hasFramedCamera {
                    bridge.cameraController.frameInitialBounds(bounds, mode: currentMode, viewSize: viewSize)
                    hasFramedCamera = true
                } else {
                    bridge.cameraController.updateBounds(bounds)
                }
            } else if !hasFramedCamera {
                hasFramedCamera = true
            }

            applyDisplayState()
        }

        private func applyDisplayState() {
            guard let builtScene else { return }

            let ceilingSet = Set(builtScene.ceilingNodes.map { ObjectIdentifier($0) })
            for (level, node) in builtScene.levelTaggedNodes {
                let hiddenByCeiling = ceilingSet.contains(ObjectIdentifier(node)) && !currentShowCeilings
                let hiddenByLevel: Bool
                if let filterLevel = currentLevelId {
                    hiddenByLevel = (level != nil && level != filterLevel)
                } else {
                    hiddenByLevel = false
                }
                node.isHidden = hiddenByCeiling || hiddenByLevel
            }

            let accent = NSColor.controlAccentColor
            for (elementId, materials) in builtScene.elementMaterials {
                let isSelected = currentSelection.contains(elementId)
                for material in materials {
                    material.emission.contents = isSelected ? accent : NSColor.black
                    material.emission.intensity = isSelected ? 0.3 : 0.0
                }
            }
        }

        private func hitTestElementId(at point: CGPoint) -> String? {
            guard let scnView, let builtScene else { return nil }
            let options: [SCNHitTestOption: Any] = [
                .searchMode: SCNHitTestSearchMode.closest.rawValue,
                .ignoreHiddenNodes: true
            ]
            let hits = scnView.hitTest(point, options: options)
            let knownIds = Set(builtScene.elementNodes.keys)
            return hits.lazy
                .compactMap { SceneKitBridge.elementId(forHitNode: $0.node, knownIds: knownIds) }
                .first
        }

        private func elementBoundsCenter(_ id: String) -> Vec3? {
            guard let node = builtScene?.elementNodes[id],
                  let bounds = worldBoundingBox(of: node) else {
                return nil
            }
            return Vec3(
                x: (bounds.min.x + bounds.max.x) * 0.5,
                y: (bounds.min.y + bounds.max.y) * 0.5,
                z: (bounds.min.z + bounds.max.z) * 0.5
            )
        }

        private func selectionBoundsCenter(_ ids: Set<String>) -> Vec3? {
            guard let builtScene else { return nil }
            var minV = Vec3(x: .infinity, y: .infinity, z: .infinity)
            var maxV = Vec3(x: -.infinity, y: -.infinity, z: -.infinity)
            var found = false
            for id in ids {
                guard let node = builtScene.elementNodes[id],
                      let box = worldBoundingBox(of: node) else {
                    continue
                }
                found = true
                minV.x = min(minV.x, box.min.x)
                minV.y = min(minV.y, box.min.y)
                minV.z = min(minV.z, box.min.z)
                maxV.x = max(maxV.x, box.max.x)
                maxV.y = max(maxV.y, box.max.y)
                maxV.z = max(maxV.z, box.max.z)
            }
            guard found else { return nil }
            return Vec3(
                x: (minV.x + maxV.x) * 0.5,
                y: (minV.y + maxV.y) * 0.5,
                z: (minV.z + maxV.z) * 0.5
            )
        }

        private func worldBoundingBox(of root: SCNNode) -> (min: Vec3, max: Vec3)? {
            var minV = Vec3(x: .infinity, y: .infinity, z: .infinity)
            var maxV = Vec3(x: -.infinity, y: -.infinity, z: -.infinity)
            var found = false

            func visit(_ node: SCNNode) {
                if !node.isHidden, node.geometry != nil {
                    let (bMin, bMax) = node.boundingBox
                    if bMin.x <= bMax.x && bMin.y <= bMax.y && bMin.z <= bMax.z {
                        let xs = [bMin.x, bMax.x]
                        let ys = [bMin.y, bMax.y]
                        let zs = [bMin.z, bMax.z]
                        for x in xs {
                            for y in ys {
                                for z in zs {
                                    let w = node.convertPosition(SCNVector3(x, y, z), to: nil)
                                    found = true
                                    minV.x = min(minV.x, Double(w.x))
                                    minV.y = min(minV.y, Double(w.y))
                                    minV.z = min(minV.z, Double(w.z))
                                    maxV.x = max(maxV.x, Double(w.x))
                                    maxV.y = max(maxV.y, Double(w.y))
                                    maxV.z = max(maxV.z, Double(w.z))
                                }
                            }
                        }
                    }
                }
                for child in node.childNodes {
                    visit(child)
                }
            }

            visit(root)
            return found ? (minV, maxV) : nil
        }
    }
}
#endif
