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
    @StateObject private var hudState = WalkHUDState()

    var body: some View {
        ZStack {
            WalkSCNRepresentable(store: store, hudState: hudState)
            WalkHUDOverlay(hudState: hudState)
        }
        .frame(minWidth: 800, minHeight: 600)
    }
}

@MainActor
final class WalkHUDState: ObservableObject {
    @Published var promptText: String?
    @Published var isMouseCaptured: Bool = false
}

/// Key codes independent of AZERTY/QWERTY keyboard layout.
enum WalkKeyCode {
    static let left: UInt16 = 0      // Q / A
    static let backward: UInt16 = 1  // S
    static let right: UInt16 = 2     // D
    static let forward: UInt16 = 13  // Z / W
    static let interact: UInt16 = 14 // E
    static let jump: UInt16 = 49     // Space
    static let escape: UInt16 = 53   // Escape
}

final class WalkSCNView: SCNView {
    var onKeysChanged: (@MainActor (Set<UInt16>, Bool) -> Void)?
    var onMouseDelta: (@MainActor (CGFloat, CGFloat) -> Void)?
    var onInteract: (@MainActor () -> Void)?
    var onCaptureChanged: (@MainActor (Bool) -> Void)?

    private var pressedKeys: Set<UInt16> = []
    private var isRunning: Bool = false
    private var isMouseCaptured: Bool = false
    private var trackingArea: NSTrackingArea?
    private var resignObserver: NSObjectProtocol?

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool { true }

    override func resignFirstResponder() -> Bool {
        releaseMouseCapture()
        clearMovementKeys()
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil {
            releaseMouseCapture()
            clearMovementKeys()
            if let resignObserver {
                NotificationCenter.default.removeObserver(resignObserver)
                self.resignObserver = nil
            }
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            window.acceptsMouseMovedEvents = true
            if let resignObserver {
                NotificationCenter.default.removeObserver(resignObserver)
            }
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.releaseMouseCapture()
                    self?.clearMovementKeys()
                }
            }
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if !isMouseCaptured {
            captureMouse()
        }
    }

    override func mouseMoved(with event: NSEvent) {
        guard isMouseCaptured else { return }
        onMouseDelta?(event.deltaX, event.deltaY)
    }

    override func mouseDragged(with event: NSEvent) {
        guard isMouseCaptured else { return }
        onMouseDelta?(event.deltaX, event.deltaY)
    }

    override func rightMouseDragged(with event: NSEvent) {
        guard isMouseCaptured else { return }
        onMouseDelta?(event.deltaX, event.deltaY)
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard isMouseCaptured else { return }
        onMouseDelta?(event.deltaX, event.deltaY)
    }

    override func keyDown(with event: NSEvent) {
        let code = event.keyCode
        if code == WalkKeyCode.escape {
            releaseMouseCapture()
            return
        }
        if code == WalkKeyCode.interact {
            if !event.isARepeat {
                onInteract?()
            }
            return
        }
        if !event.isARepeat {
            pressedKeys.insert(code)
            onKeysChanged?(pressedKeys, isRunning)
        }
    }

    override func keyUp(with event: NSEvent) {
        pressedKeys.remove(event.keyCode)
        onKeysChanged?(pressedKeys, isRunning)
    }

    override func flagsChanged(with event: NSEvent) {
        isRunning = event.modifierFlags.contains(.shift)
        onKeysChanged?(pressedKeys, isRunning)
    }

    func releaseMouseCapture() {
        guard isMouseCaptured else { return }
        isMouseCaptured = false
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        onCaptureChanged?(false)
    }

    private func captureMouse() {
        guard !isMouseCaptured else { return }
        isMouseCaptured = true
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        onCaptureChanged?(true)
    }

    private func clearMovementKeys() {
        pressedKeys.removeAll()
        isRunning = false
        onKeysChanged?(pressedKeys, false)
    }
}

private struct WalkSCNRepresentable: NSViewRepresentable {
    @ObservedObject var store: HomeStore
    @ObservedObject var hudState: WalkHUDState

    func makeCoordinator() -> Coordinator {
        Coordinator(store: store, hudState: hudState)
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

        let renderDelegate = WalkRenderDelegate(simulation: coordinator.simulation) { [weak coordinator] aimedId in
            Task { @MainActor in
                coordinator?.updateAimedElement(aimedId)
            }
        }
        coordinator.renderDelegate = renderDelegate
        scnView.delegate = renderDelegate

        scnView.onKeysChanged = { [weak coordinator] keys, running in
            coordinator?.simulation.setKeys(keys, isRunning: running)
        }
        scnView.onMouseDelta = { [weak coordinator] dx, dy in
            coordinator?.simulation.applyMouseDelta(dx: Double(dx), dy: Double(dy))
        }
        scnView.onInteract = { [weak coordinator] in
            coordinator?.interactWithAimedElement()
        }
        scnView.onCaptureChanged = { [weak coordinator] captured in
            coordinator?.hudState.isMouseCaptured = captured
        }

        store.snapshotProviders[.walk] = { [weak scnView] in
            MainActor.assumeIsolated {
                scnView?.snapshot()
            }
        }

        coordinator.scheduleRebuild(document: store.document, snapshot: store.snapshot, revision: store.revision)
        return scnView
    }

    func updateNSView(_ scnView: WalkSCNView, context: Context) {
        let coordinator = context.coordinator
        coordinator.store = store
        store.snapshotProviders[.walk] = { [weak scnView] in
            MainActor.assumeIsolated {
                scnView?.snapshot()
            }
        }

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
        static let interactionMaxDistance: Double = 250.0
        static let doorAnimationDuration: TimeInterval = 0.4
        static let lightOnIntensity: CGFloat = 800

        var store: HomeStore
        let hudState: WalkHUDState
        let simulation = WalkSimulation()

        weak var scnView: WalkSCNView?
        var floorNode: SCNNode?
        var contentHost: SCNNode?
        var renderDelegate: WalkRenderDelegate?

        var lastScheduledRevision: Int = -1
        private var buildTask: Task<Void, Never>?
        private var builtScene: BuiltScene?

        private var openDoorIds: Set<String> = []
        private var litLightIds: Set<String> = []
        private var aimedElementId: String?

        init(store: HomeStore, hudState: WalkHUDState) {
            self.store = store
            self.hudState = hudState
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

        func updateAimedElement(_ elementId: String?) {
            aimedElementId = elementId
            refreshPrompt()
        }

        func interactWithAimedElement() {
            guard let scnView, let root = scnView.scene?.rootNode else { return }
            let targetId = raycastInteractiveElement(in: root) ?? aimedElementId
            guard let targetId, let kind = simulation.interactiveKind(for: targetId) else { return }

            switch kind {
            case .doorOrWindow:
                let isNowOpen: Bool
                if openDoorIds.contains(targetId) {
                    openDoorIds.remove(targetId)
                    isNowOpen = false
                } else {
                    openDoorIds.insert(targetId)
                    isNowOpen = true
                }
                simulation.setOpenDoors(openDoorIds)

                if let doorNode = builtScene?.elementNodes[targetId] {
                    SCNTransaction.begin()
                    SCNTransaction.animationDuration = Self.doorAnimationDuration
                    SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    doorNode.eulerAngles.y = isNowOpen ? (.pi * 0.5) : 0
                    SCNTransaction.commit()
                }

            case .light:
                let isNowLit: Bool
                if litLightIds.contains(targetId) {
                    litLightIds.remove(targetId)
                    isNowLit = false
                } else {
                    litLightIds.insert(targetId)
                    isNowLit = true
                }
                if let light = builtScene?.lightNodes[targetId]?.light {
                    light.intensity = isNowLit ? Self.lightOnIntensity : 0
                }
            }

            aimedElementId = targetId
            refreshPrompt()
        }

        private func applyBuiltScene(_ built: BuiltScene, world: WalkCollisionWorld) {
            guard let contentHost else { return }
            for child in contentHost.childNodes {
                child.removeFromParentNode()
            }
            contentHost.addChildNode(built.rootNode)
            builtScene = built

            floorNode?.position.y = CGFloat(built.minFloorElevation - 0.5)

            let validIds = Set(world.interactiveKinds.keys)
            openDoorIds = openDoorIds.intersection(validIds)
            litLightIds = litLightIds.intersection(validIds)

            for doorId in openDoorIds {
                built.elementNodes[doorId]?.eulerAngles.y = .pi * 0.5
            }
            for lightId in litLightIds {
                built.lightNodes[lightId]?.light?.intensity = Self.lightOnIntensity
            }

            simulation.updateWorld(world)
            simulation.setOpenDoors(openDoorIds)
            refreshPrompt()
        }

        private func raycastInteractiveElement(in root: SCNNode) -> String? {
            let (eye, forward) = simulation.currentEyeAndForward()
            return SceneKitBridge.raycastInteractiveElement(
                in: root,
                eye: eye,
                forward: forward,
                maxDistance: Self.interactionMaxDistance,
                knownIds: simulation.interactiveKeys()
            )
        }

        private func refreshPrompt() {
            guard let elementId = aimedElementId,
                  let kind = simulation.interactiveKind(for: elementId) else {
                hudState.promptText = nil
                return
            }
            switch kind {
            case .doorOrWindow:
                hudState.promptText = openDoorIds.contains(elementId) ? "E : fermer" : "E : ouvrir"
            case .light:
                hudState.promptText = litLightIds.contains(elementId) ? "E : éteindre" : "E : allumer"
            }
        }
    }
}

private final class WalkRenderDelegate: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    private let simulation: WalkSimulation
    private let onAimChanged: @Sendable (String?) -> Void
    private let lock = NSLock()
    private var lastReportedAimId: String?

    init(simulation: WalkSimulation, onAimChanged: @escaping @Sendable (String?) -> Void) {
        self.simulation = simulation
        self.onAimChanged = onAimChanged
    }

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let frame = simulation.step(at: time)

        if let cameraNode = renderer.pointOfView {
            cameraNode.eulerAngles = SCNVector3(CGFloat(frame.pitch), 0, 0)
            if let yawNode = cameraNode.parent {
                yawNode.position = SCNVector3(frame.eyePosition.x, frame.eyePosition.y, frame.eyePosition.z)
                yawNode.eulerAngles = SCNVector3(0, CGFloat(frame.yaw), 0)
            }
        }

        var hitId: String?
        if let root = renderer.scene?.rootNode {
            hitId = SceneKitBridge.raycastInteractiveElement(
                in: root,
                eye: frame.eyePosition,
                forward: frame.forward,
                maxDistance: 250.0,
                knownIds: simulation.interactiveKeys()
            )
        }

        lock.lock()
        let changed = (hitId != lastReportedAimId)
        if changed {
            lastReportedAimId = hitId
        }
        lock.unlock()

        if changed {
            onAimChanged(hitId)
        }
    }
}

private struct WalkHUDOverlay: View {
    @ObservedObject var hudState: WalkHUDState

    var body: some View {
        ZStack {
            // Center crosshair
            ZStack {
                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 14, height: 2)
                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2, height: 14)
            }
            .shadow(color: .black.opacity(0.75), radius: 1.5)

            if let prompt = hudState.promptText {
                Text(prompt)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.black.opacity(0.68), in: Capsule())
                    .offset(y: 34)
            }

            VStack {
                Spacer()
                Text("ZQSD : se déplacer · Espace : sauter · Maj : courir · E : interagir · Échap : libérer la souris")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.black.opacity(0.62), in: Capsule())
                    .padding(.bottom, 16)
            }
        }
        .allowsHitTesting(false)
    }
}
#endif
