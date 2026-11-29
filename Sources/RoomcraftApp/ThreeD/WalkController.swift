#if os(macOS)
import AppKit
import CoreGraphics
import QuartzCore
import RoomcraftCore
import SceneKit
import SwiftUI

@MainActor
final class WalkHUDState: ObservableObject {
    @Published var promptText: String?
    @Published var isMouseCaptured: Bool = false
    @Published var isFlying: Bool = false
    @Published var isSprinting: Bool = false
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

/// Shared first-person input handler (ZQSD, Space, Shift, Control, E, mouse capture, trackpad 2-finger look).
@MainActor
final class WalkInputHandler {
    var onKeysChanged: (@MainActor (Set<UInt16>, Bool) -> Void)?
    var onMotionInputChanged: (@MainActor (Set<UInt16>, Bool, Bool, Bool) -> Void)?
    var onToggleFly: (@MainActor () -> Void)?
    var onMouseDelta: (@MainActor (CGFloat, CGFloat) -> Void)?
    var onInteract: (@MainActor () -> Void)?
    var onCaptureChanged: (@MainActor (Bool) -> Void)?

    private var pressedKeys: Set<UInt16> = []
    private var isShiftHeld: Bool = false
    private var isControlHeld: Bool = false
    private var doubleTapSprintActive: Bool = false
    private var lastForwardTapTime: TimeInterval?
    private var lastJumpTapTime: TimeInterval?
    private(set) var isMouseCaptured: Bool = false
    private var trackingArea: NSTrackingArea?
    private var resignObserver: NSObjectProtocol?

    func attach(to view: NSView, window: NSWindow?) {
        detach(from: view)
        guard let window else { return }
        window.acceptsMouseMovedEvents = true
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

    func detach(from view: NSView) {
        releaseMouseCapture()
        clearMovementKeys()
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
            self.resignObserver = nil
        }
        if let trackingArea {
            view.removeTrackingArea(trackingArea)
            self.trackingArea = nil
        }
    }

    func updateTrackingArea(in view: NSView) {
        if let trackingArea {
            view.removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: view.bounds,
            options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
            owner: view,
            userInfo: nil
        )
        view.addTrackingArea(area)
        trackingArea = area
    }

    func handleMouseDown(in view: NSView) {
        view.window?.makeFirstResponder(view)
        if !isMouseCaptured {
            captureMouse()
        }
    }

    func handleMouseDeltaEvent(_ event: NSEvent) {
        guard isMouseCaptured else { return }
        onMouseDelta?(event.deltaX, event.deltaY)
    }

    func handleScrollWheel(_ event: NSEvent) {
        // Trackpad two-finger look without mouse capture.
        guard event.hasPreciseScrollingDeltas, !isMouseCaptured else { return }
        onMouseDelta?(event.scrollingDeltaX, event.scrollingDeltaY)
    }

    @discardableResult
    func handleKeyDown(_ event: NSEvent) -> Bool {
        isShiftHeld = event.modifierFlags.contains(.shift)
        isControlHeld = event.modifierFlags.contains(.control)

        let code = event.keyCode
        if code == WalkKeyCode.escape {
            releaseMouseCapture()
            return true
        }
        if code == WalkKeyCode.interact {
            if !event.isARepeat {
                onInteract?()
            }
            return true
        }
        switch code {
        case WalkKeyCode.left, WalkKeyCode.backward, WalkKeyCode.right, WalkKeyCode.forward, WalkKeyCode.jump:
            if !event.isARepeat && !pressedKeys.contains(code) {
                let now = event.timestamp > 0 ? event.timestamp : CACurrentMediaTime()
                let doubleTapWindow = max(0.05, AppPreferences.shared.doubleTapMilliseconds / 1000.0)

                if code == WalkKeyCode.forward {
                    if let prev = lastForwardTapTime, (now - prev) <= doubleTapWindow {
                        doubleTapSprintActive = true
                        lastForwardTapTime = nil
                    } else {
                        lastForwardTapTime = now
                    }
                } else if code == WalkKeyCode.jump {
                    if AppPreferences.shared.flyEnabled {
                        if let prev = lastJumpTapTime, (now - prev) <= doubleTapWindow {
                            lastJumpTapTime = nil
                            onToggleFly?()
                        } else {
                            lastJumpTapTime = now
                        }
                    } else {
                        lastJumpTapTime = nil
                    }
                }

                pressedKeys.insert(code)
                notifyInputChanged()
            }
            return true
        default:
            return false
        }
    }

    func handleKeyUp(_ event: NSEvent) {
        isShiftHeld = event.modifierFlags.contains(.shift)
        isControlHeld = event.modifierFlags.contains(.control)
        let code = event.keyCode
        if pressedKeys.remove(code) != nil {
            if code == WalkKeyCode.forward {
                doubleTapSprintActive = false
            }
            notifyInputChanged()
        }
    }

    func handleFlagsChanged(_ event: NSEvent) {
        let nextShift = event.modifierFlags.contains(.shift)
        let nextControl = event.modifierFlags.contains(.control)
        if nextShift != isShiftHeld || nextControl != isControlHeld {
            isShiftHeld = nextShift
            isControlHeld = nextControl
            notifyInputChanged()
        }
    }

    func captureMouse() {
        guard !isMouseCaptured else { return }
        isMouseCaptured = true
        CGAssociateMouseAndMouseCursorPosition(0)
        NSCursor.hide()
        onCaptureChanged?(true)
    }

    func releaseMouseCapture() {
        guard isMouseCaptured else { return }
        isMouseCaptured = false
        CGAssociateMouseAndMouseCursorPosition(1)
        NSCursor.unhide()
        onCaptureChanged?(false)
    }

    func clearMovementKeys() {
        pressedKeys.removeAll()
        isShiftHeld = false
        isControlHeld = false
        doubleTapSprintActive = false
        lastForwardTapTime = nil
        lastJumpTapTime = nil
        notifyInputChanged()
    }

    private func notifyInputChanged() {
        let wantsSprint = pressedKeys.contains(WalkKeyCode.forward)
            && !pressedKeys.contains(WalkKeyCode.backward)
            && (isShiftHeld || doubleTapSprintActive)
        onKeysChanged?(pressedKeys, wantsSprint)
        onMotionInputChanged?(pressedKeys, isShiftHeld, isControlHeld, doubleTapSprintActive)
    }
}

/// Shared first-person walk simulation, door/light interaction, and HUD controller.
@MainActor
final class WalkController {
    nonisolated static let interactionMaxDistance: Double = 250.0
    static let doorAnimationDuration: TimeInterval = 0.4
    static let lightOnIntensity: CGFloat = 800

    let simulation = WalkSimulation()
    let hudState = WalkHUDState()

    weak var scnView: SCNView?
    weak var builtScene: BuiltScene?
    var renderDelegate: WalkRenderDelegate?

    private var openDoorIds: Set<String> = []
    private var litLightIds: Set<String> = []
    private var aimedElementId: String?

    func syncPreferences(_ prefs: AppPreferences = .shared) {
        simulation.setPreferences(
            walkSpeed: prefs.walkSpeed,
            walkSprintMultiplier: prefs.walkSprintMultiplier,
            flyEnabled: prefs.flyEnabled,
            flySpeed: prefs.flySpeed,
            stepHeight: prefs.stepHeight,
            jumpHeight: prefs.jumpHeight,
            mouseLookSensitivity: prefs.mouseLookSensitivity,
            invertMouseLookY: prefs.invertMouseLookY
        )
    }

    func bind(to input: WalkInputHandler) {
        input.onMotionInputChanged = { [weak self] keys, shiftHeld, controlHeld, doubleTapSprint in
            guard let self else { return }
            self.syncPreferences()
            self.simulation.setInputState(
                keys: keys,
                isShiftHeld: shiftHeld,
                isControlHeld: controlHeld,
                doubleTapSprint: doubleTapSprint
            )
        }
        input.onToggleFly = { [weak self] in
            guard let self else { return }
            self.syncPreferences()
            self.simulation.toggleFlying()
        }
        input.onMouseDelta = { [weak self] dx, dy in
            guard let self else { return }
            let prefs = AppPreferences.shared
            self.simulation.applyMouseDelta(
                dx: Double(dx),
                dy: Double(dy),
                sensitivity: prefs.mouseLookSensitivity,
                invertY: prefs.invertMouseLookY
            )
        }
        input.onInteract = { [weak self] in
            self?.interactWithAimedElement()
        }
        input.onCaptureChanged = { [weak self] captured in
            self?.hudState.isMouseCaptured = captured
        }
    }

    func makeRenderDelegate() -> WalkRenderDelegate {
        let delegate = WalkRenderDelegate(
            simulation: simulation,
            onAimChanged: { [weak self] aimedId in
                Task { @MainActor in
                    self?.updateAimedElement(aimedId)
                }
            },
            onMotionStateChanged: { [weak self] flying, sprinting in
                Task { @MainActor in
                    self?.hudState.isFlying = flying
                    self?.hudState.isSprinting = sprinting
                }
            }
        )
        self.renderDelegate = delegate
        return delegate
    }

    func applyBuiltScene(_ built: BuiltScene, world: WalkCollisionWorld, resetSpawn: Bool = false) {
        builtScene = built

        let validIds = Set(world.interactiveKinds.keys)
        openDoorIds = openDoorIds.intersection(validIds)
        litLightIds = litLightIds.intersection(validIds)

        for doorId in openDoorIds {
            built.elementNodes[doorId]?.eulerAngles.y = .pi * 0.5
        }
        for lightId in litLightIds {
            built.lightNodes[lightId]?.light?.intensity = Self.lightOnIntensity
        }

        simulation.updateWorld(world, resetSpawn: resetSpawn)
        simulation.setOpenDoors(openDoorIds)
        if resetSpawn {
            hudState.isFlying = false
            hudState.isSprinting = false
        }
        refreshPrompt()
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

final class WalkRenderDelegate: NSObject, SCNSceneRendererDelegate, @unchecked Sendable {
    private let simulation: WalkSimulation
    private let onAimChanged: @Sendable (String?) -> Void
    private let onMotionStateChanged: (@Sendable (Bool, Bool) -> Void)?
    private let lock = NSLock()
    private let sceneLock = NSLock()
    private var lastReportedAimId: String?
    private var lastReportedFlying: Bool = false
    private var lastReportedSprinting: Bool = false

    init(
        simulation: WalkSimulation,
        onAimChanged: @escaping @Sendable (String?) -> Void,
        onMotionStateChanged: (@Sendable (Bool, Bool) -> Void)? = nil
    ) {
        self.simulation = simulation
        self.onAimChanged = onAimChanged
        self.onMotionStateChanged = onMotionStateChanged
    }

    /// Serializes scene graph swaps against the SceneKit render callback so hitTest never reads a mutating tree.
    @MainActor
    func withSceneLock(_ body: @MainActor () -> Void) {
        sceneLock.lock()
        defer { sceneLock.unlock() }
        body()
    }

    func renderer(_ renderer: any SCNSceneRenderer, updateAtTime time: TimeInterval) {
        guard sceneLock.try() else { return }
        defer { sceneLock.unlock() }

        let frame = simulation.step(at: time)

        if let cameraNode = renderer.pointOfView {
            cameraNode.eulerAngles = SCNVector3(CGFloat(frame.pitch), 0, 0)
            if let camera = cameraNode.camera {
                let targetFov = CGFloat(frame.fieldOfView)
                if abs(camera.fieldOfView - targetFov) > 0.01 {
                    camera.fieldOfView = targetFov
                }
            }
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
                maxDistance: WalkController.interactionMaxDistance,
                knownIds: simulation.interactiveKeys()
            )
        }

        lock.lock()
        let aimChanged = (hitId != lastReportedAimId)
        if aimChanged {
            lastReportedAimId = hitId
        }
        let motionChanged = (frame.isFlying != lastReportedFlying) || (frame.isSprinting != lastReportedSprinting)
        if motionChanged {
            lastReportedFlying = frame.isFlying
            lastReportedSprinting = frame.isSprinting
        }
        lock.unlock()

        if aimChanged {
            onAimChanged(hitId)
        }
        if motionChanged {
            onMotionStateChanged?(frame.isFlying, frame.isSprinting)
        }
    }
}

struct WalkHUDOverlay: View {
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
                if hudState.isFlying || hudState.isSprinting {
                    HStack(spacing: 6) {
                        if hudState.isFlying {
                            statusBadge("Vol")
                        }
                        if hudState.isSprinting {
                            statusBadge("Sprint")
                        }
                        Spacer()
                    }
                    .padding(.top, 14)
                    .padding(.horizontal, 14)
                }

                Spacer()

                Text("ZQSD : se déplacer · Z Z ou Maj : sprinter · Espace Espace : voler · Espace / Ctrl : monter / descendre · E : interagir · Échap : libérer la souris")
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

    private func statusBadge(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(.white.opacity(0.92))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color.black.opacity(0.5), in: Capsule())
    }
}
#endif
