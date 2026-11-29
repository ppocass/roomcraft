#if os(macOS)
import AppKit
import CoreGraphics
import QuartzCore
import RoomcraftCore
import SceneKit
import SwiftUI

/// First-person walk view synchronized with HomeStore.
struct WalkView: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var prefs = AppPreferences.shared
    @StateObject private var controller = WalkControllerHolder()

    var body: some View {
        ZStack {
            WalkSCNRepresentable(store: store, controller: controller.walk, prefs: prefs)
            WalkHUDOverlay(hudState: controller.walk.hudState)
        }
        .frame(minWidth: 800, minHeight: 600)
    }
}

@MainActor
private final class WalkControllerHolder: ObservableObject {
    let walk = WalkController()
}

final class WalkSCNView: SCNView {
    let input = WalkInputHandler()

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool { true }

    override func resignFirstResponder() -> Bool {
        input.releaseMouseCapture()
        input.clearMovementKeys()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            input.detach(from: self)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        input.attach(to: self, window: window)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        input.updateTrackingArea(in: self)
    }

    override func mouseDown(with event: NSEvent) {
        input.handleMouseDown(in: self)
    }

    override func mouseMoved(with event: NSEvent) {
        input.handleMouseDeltaEvent(event)
    }

    override func mouseDragged(with event: NSEvent) {
        input.handleMouseDeltaEvent(event)
    }

    override func rightMouseDragged(with event: NSEvent) {
        input.handleMouseDeltaEvent(event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        input.handleMouseDeltaEvent(event)
    }

    override func scrollWheel(with event: NSEvent) {
        input.handleScrollWheel(event)
    }

    override func keyDown(with event: NSEvent) {
        if !input.handleKeyDown(event) {
            super.keyDown(with: event)
        }
    }

    override func keyUp(with event: NSEvent) {
        input.handleKeyUp(event)
    }

    override func flagsChanged(with event: NSEvent) {
        input.handleFlagsChanged(event)
    }

    func releaseMouseCapture() {
        input.releaseMouseCapture()
    }
}

private struct WalkSCNRepresentable: NSViewRepresentable {
    @ObservedObject var store: HomeStore
    let controller: WalkController
    @ObservedObject var prefs: AppPreferences

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, walkController: controller)
    }

    func makeNSView(context: Context) -> WalkSCNView {
        let scnView = WalkSCNView(frame: .zero, options: nil)
        scnView.allowsCameraControl = false
        scnView.autoenablesDefaultLighting = false
        scnView.antialiasingMode = .multisampling4X
        scnView.isPlaying = true

        let scene = SCNScene()
        scene.background.contents = SceneKitBridge.skyGradientImage()

        let yawNode = SCNNode()
        yawNode.name = "walkYaw"
        let cameraNode = SCNNode()
        cameraNode.name = "walkCamera"
        let camera = SCNCamera()
        camera.fieldOfView = 65
        camera.zNear = 5
        camera.zFar = 100_000
        camera.automaticallyAdjustsZRange = true
        cameraNode.camera = camera
        yawNode.addChildNode(cameraNode)
        scene.rootNode.addChildNode(yawNode)

        let ambientLight = SCNLight()
        ambientLight.type = .ambient
        ambientLight.intensity = 350
        ambientLight.color = NSColor.white
        let ambientNode = SCNNode()
        ambientNode.light = ambientLight
        scene.rootNode.addChildNode(ambientNode)

        let directionalLight = SCNLight()
        directionalLight.type = .directional
        directionalLight.intensity = 550
        directionalLight.color = NSColor.white
        directionalLight.castsShadow = true
        directionalLight.shadowMode = .deferred
        directionalLight.shadowRadius = 4
        directionalLight.shadowSampleCount = 8
        directionalLight.shadowColor = NSColor.black.withAlphaComponent(0.3)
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
        contentHost.name = "walkContentHost"
        scene.rootNode.addChildNode(contentHost)

        scnView.scene = scene
        scnView.pointOfView = cameraNode

        let coordinator = context.coordinator
        coordinator.scnView = scnView
        coordinator.floorNode = floorNode
        coordinator.contentHost = contentHost

        let walk = coordinator.walkController
        walk.scnView = scnView
        walk.syncPreferences(prefs)
        walk.bind(to: scnView.input)
        scnView.delegate = walk.makeRenderDelegate()

        store.snapshotProviders[.walk] = SceneKitBridge.snapshotProvider(for: scnView)

        coordinator.scheduleRebuild(document: store.document, snapshot: store.snapshot, revision: store.revision)
        return scnView
    }

    func updateNSView(_ scnView: WalkSCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.store = store
        coordinator.walkController.syncPreferences(prefs)
        store.snapshotProviders[.walk] = SceneKitBridge.snapshotProvider(for: scnView)

        if coordinator.lastScheduledRevision != store.revision {
            coordinator.scheduleRebuild(document: store.document, snapshot: store.snapshot, revision: store.revision)
        }
    }

    static func dismantleNSView(_ scnView: WalkSCNView, coordinator: Coordinator) {
        scnView.releaseMouseCapture()
        scnView.delegate = nil
        coordinator.cancelBuild()
        if coordinator.store.snapshotProviders[.walk] != nil {
            coordinator.store.snapshotProviders[.walk] = nil
        }
    }

    @MainActor
    final class Coordinator {
        var store: HomeStore
        let walkController: WalkController

        weak var scnView: WalkSCNView?
        var floorNode: SCNNode?
        var contentHost: SCNNode?

        var lastScheduledRevision: Int = -1
        private var buildTask: Task<Void, Never>?

        init(store: HomeStore, walkController: WalkController) {
            self.store = store
            self.walkController = walkController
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
                    let world = await Task.detached(priority: .userInitiated) {
                        WalkCollisionWorld.build(from: snapshot)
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

        private func applyBuiltScene(_ built: BuiltScene, world: WalkCollisionWorld) {
            guard let contentHost else { return }
            let wasPlaying = scnView?.isPlaying ?? false
            if wasPlaying {
                scnView?.isPlaying = false
            }
            let swapScene: @MainActor () -> Void = {
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0
                for child in contentHost.childNodes {
                    child.removeFromParentNode()
                }
                contentHost.addChildNode(built.rootNode)
                self.floorNode?.position.y = CGFloat(built.minFloorElevation - 0.5)
                self.walkController.applyBuiltScene(built, world: world)
                SCNTransaction.commit()
            }
            if let delegate = walkController.renderDelegate {
                delegate.withSceneLock(swapScene)
            } else {
                swapScene()
            }
            if wasPlaying {
                scnView?.isPlaying = true
            }
        }
    }
}
#endif
