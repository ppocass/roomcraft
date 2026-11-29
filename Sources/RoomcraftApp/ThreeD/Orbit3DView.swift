#if os(macOS)
import AppKit
import RoomcraftCore
import SceneKit
import SwiftUI

/// Orbit 3D scene view synchronized with HomeStore.
struct Orbit3DView: View {
    @ObservedObject var store: HomeStore
    @Environment(\.openWindow) private var openWindow

    @State private var showCeilings = false
    @State private var selectedLevelId: String? = nil

    private var sortedLevels: [HomeLevel] {
        store.snapshot.levels.sorted {
            if $0.elevationIndex != $1.elevationIndex {
                return $0.elevationIndex < $1.elevationIndex
            }
            return $0.elevation < $1.elevation
        }
    }

    var body: some View {
        OrbitSCNRepresentable(
            store: store,
            showCeilings: showCeilings,
            selectedLevelId: selectedLevelId
        )
        .frame(minWidth: 800, minHeight: 600)
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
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

                Button("Promenade") {
                    openWindow(
                        id: RoomcraftWindowKind.walk.rawValue,
                        value: WindowTarget(storeId: store.id)
                    )
                }
            }
        }
        .onChange(of: store.snapshot.levels) { _, newLevels in
            if let current = selectedLevelId, !newLevels.contains(where: { $0.id == current }) {
                selectedLevelId = nil
            }
        }
    }
}

private final class OrbitSCNView: SCNView {
    var onClick: (@MainActor (CGPoint, Bool) -> Void)?
    private var mouseDownLocation: CGPoint?

    override func mouseDown(with event: NSEvent) {
        let start = event.locationInWindow
        mouseDownLocation = start
        super.mouseDown(with: event)

        // SCNView with allowsCameraControl may consume mouseUp inside an internal tracking loop.
        if let endEvent = NSApp.currentEvent, endEvent.type == .leftMouseUp {
            mouseDownLocation = nil
            handlePotentialClick(start: start, endEvent: endEvent)
        }
    }

    override func mouseUp(with event: NSEvent) {
        let start = mouseDownLocation
        mouseDownLocation = nil
        super.mouseUp(with: event)
        if let start {
            handlePotentialClick(start: start, endEvent: event)
        }
    }

    private func handlePotentialClick(start: CGPoint, endEvent: NSEvent) {
        let end = endEvent.locationInWindow
        guard hypot(end.x - start.x, end.y - start.y) < 4.0 else { return }
        let viewPoint = convert(end, from: nil)
        let shift = endEvent.modifierFlags.contains(.shift)
        onClick?(viewPoint, shift)
    }
}

private struct OrbitSCNRepresentable: NSViewRepresentable {
    @ObservedObject var store: HomeStore
    var showCeilings: Bool
    var selectedLevelId: String?

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store)
    }

    func makeNSView(context: Context) -> OrbitSCNView {
        let scnView = OrbitSCNView(frame: .zero, options: nil)
        scnView.allowsCameraControl = true
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X

        let scene = SCNScene()
        scene.background.contents = SceneKitBridge.skyGradientImage()

        let cameraNode = SCNNode()
        cameraNode.name = "orbitCamera"
        let camera = SCNCamera()
        camera.fieldOfView = 50
        camera.zNear = 5
        camera.zFar = 100_000
        camera.automaticallyAdjustsZRange = true
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(600, 500, 600)
        cameraNode.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(cameraNode)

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
        scnView.pointOfView = cameraNode

        let coordinator = context.coordinator
        coordinator.scnView = scnView
        coordinator.cameraNode = cameraNode
        coordinator.floorNode = floorNode
        coordinator.directionalNode = directionalNode
        coordinator.contentHost = contentHost

        scnView.onClick = { [weak coordinator] point, shift in
            coordinator?.handleClick(at: point, additive: shift)
        }

        store.snapshotProviders[.orbit] = { [weak scnView] in
            MainActor.assumeIsolated {
                scnView?.snapshot()
            }
        }

        coordinator.syncDisplayOptions(
            showCeilings: showCeilings,
            selectedLevelId: selectedLevelId,
            selection: store.selection
        )
        coordinator.scheduleRebuild(document: store.document, snapshot: store.snapshot, revision: store.revision)

        return scnView
    }

    func updateNSView(_ scnView: OrbitSCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.store = store
        store.snapshotProviders[.orbit] = { [weak scnView] in
            MainActor.assumeIsolated {
                scnView?.snapshot()
            }
        }

        if coordinator.lastScheduledRevision != store.revision {
            coordinator.scheduleRebuild(document: store.document, snapshot: store.snapshot, revision: store.revision)
        }
        coordinator.syncDisplayOptions(
            showCeilings: showCeilings,
            selectedLevelId: selectedLevelId,
            selection: store.selection
        )
    }

    static func dismantleNSView(_ scnView: OrbitSCNView, coordinator: Coordinator) {
        coordinator.cancelBuild()
        if coordinator.store.snapshotProviders[.orbit] != nil {
            coordinator.store.snapshotProviders[.orbit] = nil
        }
    }

    @MainActor
    final class Coordinator {
        var store: HomeStore
        weak var scnView: OrbitSCNView?
        var cameraNode: SCNNode?
        var floorNode: SCNNode?
        var directionalNode: SCNNode?
        var contentHost: SCNNode?

        var lastScheduledRevision: Int = -1
        private var buildTask: Task<Void, Never>?
        private var builtScene: BuiltScene?
        private var hasFramedCamera = false

        private var currentShowCeilings = false
        private var currentLevelId: String?
        private var currentSelection: Set<String> = []

        init(store: HomeStore) {
            self.store = store
        }

        func cancelBuild() {
            buildTask?.cancel()
            buildTask = nil
        }

        func scheduleRebuild(document: Sh3dDocument, snapshot: HomeSnapshot, revision: Int) {
            lastScheduledRevision = revision
            buildTask?.cancel()
            buildTask = Task { [weak self] in
                do {
                    let payload = try await SceneKitBridge.preparePayload(document: document, snapshot: snapshot)
                    guard !Task.isCancelled, let self else { return }
                    let built = SceneKitBridge.buildScene(from: payload, snapshot: snapshot, includeOmniLights: false)
                    self.applyBuiltScene(built)
                } catch is CancellationError {
                    return
                } catch {
                    return
                }
            }
        }

        func syncDisplayOptions(showCeilings: Bool, selectedLevelId: String?, selection: Set<String>) {
            currentShowCeilings = showCeilings
            currentLevelId = selectedLevelId
            currentSelection = selection
            applyDisplayState()
        }

        func handleClick(at point: CGPoint, additive: Bool) {
            guard let scnView, let builtScene else { return }
            let options: [SCNHitTestOption: Any] = [
                .searchMode: SCNHitTestSearchMode.closest.rawValue,
                .ignoreHiddenNodes: true
            ]
            let hits = scnView.hitTest(point, options: options)
            let knownIds = Set(builtScene.elementNodes.keys)
            let hitElementId = hits.lazy
                .compactMap { SceneKitBridge.elementId(forHitNode: $0.node, knownIds: knownIds) }
                .first

            if let hitElementId {
                if additive {
                    if store.selection.contains(hitElementId) {
                        store.selection.remove(hitElementId)
                    } else {
                        store.selection.insert(hitElementId)
                    }
                } else {
                    store.selection = [hitElementId]
                }
            } else if !additive {
                store.selection = []
            }
        }

        private func applyBuiltScene(_ built: BuiltScene) {
            guard let contentHost else { return }
            for child in contentHost.childNodes {
                child.removeFromParentNode()
            }
            contentHost.addChildNode(built.rootNode)
            builtScene = built

            floorNode?.position.y = CGFloat(built.minFloorElevation - 0.5)

            if !hasFramedCamera, let bounds = built.bounds {
                frameCamera(on: bounds)
                hasFramedCamera = true
            } else if !hasFramedCamera {
                hasFramedCamera = true
            }

            applyDisplayState()
        }

        private func frameCamera(on bounds: SceneBuildPayload.Bounds) {
            guard let cameraNode, let scnView else { return }
            let c = bounds.center
            let s = bounds.size
            let diag = sqrt(s.x * s.x + s.y * s.y + s.z * s.z)
            let radius = max(diag * 0.5, 200.0)
            let distance = radius * 2.1

            // 3/4 view from above.
            let dirX = 0.62
            let dirY = 0.68
            let dirZ = 0.62
            let len = sqrt(dirX * dirX + dirY * dirY + dirZ * dirZ)

            let target = SCNVector3(c.x, c.y, c.z)
            cameraNode.position = SCNVector3(
                c.x + (dirX / len) * distance,
                c.y + (dirY / len) * distance,
                c.z + (dirZ / len) * distance
            )
            cameraNode.look(at: target)
            scnView.defaultCameraController.target = target

            if let directionalNode {
                directionalNode.position = SCNVector3(
                    c.x + radius * 1.4,
                    c.y + max(radius * 2.2, 800.0),
                    c.z + radius * 1.0
                )
                directionalNode.look(at: target)
            }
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
    }
}
#endif
