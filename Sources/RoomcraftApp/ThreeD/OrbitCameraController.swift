#if os(macOS)
import AppKit
import QuartzCore
import RoomcraftCore
import SceneKit
import simd

enum View3DMode: String, CaseIterable, Identifiable, Sendable {
    case aerial
    case top
    case front
    case walk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aerial: return "Aérienne"
        case .top: return "Dessus"
        case .front: return "Face"
        case .walk: return "Visite"
        }
    }
}

/// Manages camera state, gestures, framing, and 0.5 s animated transitions for Aerial / Top / Front 3D modes.
@MainActor
final class OrbitCameraController {
    static let transitionDuration: TimeInterval = 0.5
    static let minAerialPitch: Double = 5.0 * .pi / 180.0
    static let maxAerialPitch: Double = 89.0 * .pi / 180.0
    static let minDistance: Double = 30.0
    static let maxDistance: Double = 50_000.0
    static let minOrthoScale: Double = 25.0
    static let maxOrthoScale: Double = 30_000.0
    static let aerialFOV: CGFloat = 50.0

    weak var scnView: SCNView?
    weak var cameraNode: SCNNode?
    weak var directionalNode: SCNNode?

    // Aerial spherical orbit state
    private(set) var aerialTarget = Vec3(x: 0, y: 0, z: 0)
    private(set) var aerialDistance: Double = 800.0
    private(set) var aerialYaw: Double = .pi * 0.25
    private(set) var aerialPitch: Double = 40.0 * .pi / 180.0

    // Orthographic Top state
    private var topTarget = Vec3(x: 0, y: 0, z: 0)
    private var topScale: Double = 500.0
    private var topElevation: Double = 2500.0

    // Orthographic Front (South elevation) state
    private var frontTarget = Vec3(x: 0, y: 125, z: 0)
    private var frontScale: Double = 400.0
    private var frontDistanceZ: Double = 2500.0

    private var sceneBounds: SceneBuildPayload.Bounds?
    private var lastBoundsCenter = Vec3(x: 0, y: 0, z: 0)

    func frameInitialBounds(_ bounds: SceneBuildPayload.Bounds, mode: View3DMode, viewSize: CGSize) {
        sceneBounds = bounds
        let c = bounds.center
        let s = bounds.size
        lastBoundsCenter = c

        let diag = sqrt(s.x * s.x + s.y * s.y + s.z * s.z)
        let radius = max(diag * 0.5, 200.0)
        aerialTarget = c
        aerialDistance = radius * 2.1
        aerialYaw = .pi * 0.25
        aerialPitch = atan2(0.68, hypot(0.62, 0.62))

        let aspect = viewSize.height > 1 ? Double(viewSize.width / viewSize.height) : (4.0 / 3.0)
        let safeAspect = max(0.25, aspect)

        topTarget = c
        topElevation = bounds.max.y + max(2000.0, radius * 2.0)
        topScale = max(120.0, max(s.z * 0.5, (s.x * 0.5) / safeAspect) * 1.15)

        frontTarget = c
        frontDistanceZ = bounds.max.z + max(2000.0, radius * 2.0)
        frontScale = max(120.0, max(s.y * 0.5, (s.x * 0.5) / safeAspect) * 1.15)

        if let directionalNode {
            directionalNode.position = SCNVector3(
                c.x + radius * 1.4,
                c.y + max(radius * 2.2, 800.0),
                c.z + radius * 1.0
            )
            directionalNode.look(at: SCNVector3(c.x, c.y, c.z))
        }

        if mode != .walk {
            applyModePose(mode, animated: false)
        }
    }

    func updateBounds(_ bounds: SceneBuildPayload.Bounds) {
        sceneBounds = bounds
        lastBoundsCenter = bounds.center
        let radius = max(sqrt(bounds.size.x * bounds.size.x + bounds.size.y * bounds.size.y + bounds.size.z * bounds.size.z) * 0.5, 200.0)
        topElevation = max(topElevation, bounds.max.y + max(2000.0, radius * 2.0))
        frontDistanceZ = max(frontDistanceZ, bounds.max.z + max(2000.0, radius * 2.0))
    }

    func transition(from previousMode: View3DMode, to newMode: View3DMode) {
        guard newMode != .walk, let cameraNode, let camera = cameraNode.camera else { return }

        if previousMode == .aerial || previousMode == .walk {
            if newMode == .top || newMode == .front {
                // Seed orthographic scale from current perspective framing to avoid a visual pop.
                let vFovRad = Double(camera.fieldOfView) * .pi / 180.0
                let approxDist = previousMode == .aerial ? aerialDistance : max(300.0, topScale)
                let startScale = max(Self.minOrthoScale, min(Self.maxOrthoScale, approxDist * tan(vFovRad * 0.5)))
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0
                camera.usesOrthographicProjection = true
                camera.orthographicScale = startScale
                SCNTransaction.commit()
            }
        } else if (previousMode == .top || previousMode == .front) && newMode == .aerial {
            // Convert orthographic scale back to equivalent perspective camera distance before animating.
            let vFovRad = Double(Self.aerialFOV) * .pi / 180.0
            let equivDist = max(Self.minDistance, camera.orthographicScale / max(0.1, tan(vFovRad * 0.5)))
            let currentTarget = previousMode == .top ? topTarget : frontTarget
            let forward = cameraForward(from: cameraNode)
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            camera.usesOrthographicProjection = false
            camera.fieldOfView = Self.aerialFOV
            cameraNode.position = SCNVector3(
                currentTarget.x - forward.x * equivDist,
                currentTarget.y - forward.y * equivDist,
                currentTarget.z - forward.z * equivDist
            )
            SCNTransaction.commit()
        }

        applyModePose(newMode, animated: true)
    }

    func applyModePose(_ mode: View3DMode, animated: Bool) {
        guard mode != .walk, let cameraNode, let camera = cameraNode.camera else { return }

        let commitPose = {
            switch mode {
            case .aerial:
                camera.usesOrthographicProjection = false
                camera.fieldOfView = Self.aerialFOV
                let cosP = cos(self.aerialPitch)
                let sinP = sin(self.aerialPitch)
                let px = self.aerialTarget.x + self.aerialDistance * cosP * sin(self.aerialYaw)
                let py = self.aerialTarget.y + self.aerialDistance * sinP
                let pz = self.aerialTarget.z + self.aerialDistance * cosP * cos(self.aerialYaw)
                cameraNode.position = SCNVector3(px, py, pz)
                let qY = simd_quatf(angle: Float(self.aerialYaw), axis: SIMD3<Float>(0, 1, 0))
                let qX = simd_quatf(angle: Float(-self.aerialPitch), axis: SIMD3<Float>(1, 0, 0))
                cameraNode.simdOrientation = qY * qX

            case .top:
                camera.usesOrthographicProjection = true
                camera.orthographicScale = self.topScale
                cameraNode.position = SCNVector3(self.topTarget.x, self.topElevation, self.topTarget.z)
                cameraNode.simdOrientation = simd_quatf(angle: Float(-Double.pi * 0.5), axis: SIMD3<Float>(1, 0, 0))

            case .front:
                camera.usesOrthographicProjection = true
                camera.orthographicScale = self.frontScale
                cameraNode.position = SCNVector3(self.frontTarget.x, self.frontTarget.y, self.frontDistanceZ)
                cameraNode.simdOrientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))

            case .walk:
                break
            }
        }

        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = Self.transitionDuration
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            commitPose()
            SCNTransaction.commit()
        } else {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            commitPose()
            SCNTransaction.commit()
        }
    }

    // MARK: - Gestures

    func orbit(dx: Double, dy: Double, sensitivity: Double) {
        let sens = 0.008 * max(0.1, sensitivity)
        aerialYaw -= dx * sens
        let clampedPitch = min(Self.maxAerialPitch, max(Self.minAerialPitch, aerialPitch + dy * sens))
        aerialPitch = clampedPitch
        applyModePose(.aerial, animated: false)
    }

    func rotateYaw(degrees: Double, sensitivity: Double) {
        let rad = degrees * (.pi / 180.0) * max(0.1, sensitivity)
        aerialYaw += rad
        aerialPitch = min(Self.maxAerialPitch, max(Self.minAerialPitch, aerialPitch))
        applyModePose(.aerial, animated: false)
    }

    func pan(mode: View3DMode, dx: Double, dy: Double, viewSize: CGSize) {
        let viewHeight = max(1.0, Double(viewSize.height))
        switch mode {
        case .aerial:
            let vFovRad = Double(cameraNode?.camera?.fieldOfView ?? Self.aerialFOV) * .pi / 180.0
            let worldPerPixel = (2.0 * aerialDistance * tan(vFovRad * 0.5)) / viewHeight
            let rightX = cos(aerialYaw)
            let rightZ = -sin(aerialYaw)
            let upX = -sin(aerialPitch) * sin(aerialYaw)
            let upY = cos(aerialPitch)
            let upZ = -sin(aerialPitch) * cos(aerialYaw)

            aerialTarget.x += (-rightX * dx + upX * dy) * worldPerPixel
            aerialTarget.y += upY * dy * worldPerPixel
            aerialTarget.z += (-rightZ * dx + upZ * dy) * worldPerPixel
            applyModePose(.aerial, animated: false)

        case .top:
            let worldPerPixel = (2.0 * topScale) / viewHeight
            topTarget.x -= dx * worldPerPixel
            topTarget.z -= dy * worldPerPixel
            applyModePose(.top, animated: false)

        case .front:
            let worldPerPixel = (2.0 * frontScale) / viewHeight
            frontTarget.x -= dx * worldPerPixel
            frontTarget.y += dy * worldPerPixel
            applyModePose(.front, animated: false)

        case .walk:
            break
        }
    }

    func zoom(mode: View3DMode, factor: Double) {
        let safeFactor = min(4.0, max(0.25, factor))
        switch mode {
        case .aerial:
            aerialDistance = min(Self.maxDistance, max(Self.minDistance, aerialDistance / safeFactor))
            applyModePose(.aerial, animated: false)
        case .top:
            topScale = min(Self.maxOrthoScale, max(Self.minOrthoScale, topScale / safeFactor))
            applyModePose(.top, animated: false)
        case .front:
            frontScale = min(Self.maxOrthoScale, max(Self.minOrthoScale, frontScale / safeFactor))
            applyModePose(.front, animated: false)
        case .walk:
            break
        }
    }

    func centerOn(worldPoint: Vec3, mode: View3DMode, animated: Bool) {
        switch mode {
        case .aerial:
            aerialTarget = worldPoint
            applyModePose(.aerial, animated: animated)
        case .top:
            topTarget = worldPoint
            applyModePose(.top, animated: animated)
        case .front:
            frontTarget = worldPoint
            applyModePose(.front, animated: animated)
        case .walk:
            break
        }
    }

    // MARK: - Stored Camera (SH3D viewpoints)

    func currentStoredCameraState(name: String, viewSize: CGSize) -> StoredCamera? {
        guard let view = scnView, let pov = view.pointOfView, let cam = pov.camera else { return nil }
        let t = pov.presentation.simdWorldTransform
        let pos = SCNVector3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
        let fwdCol = -t.columns.2
        let forward = Vec3(x: Double(fwdCol.x), y: Double(fwdCol.y), z: Double(fwdCol.z))
        let aspect = viewSize.height > 1 ? Double(viewSize.width / viewSize.height) : (4.0 / 3.0)
        return StoredCamera.fromSceneCamera(
            name: name,
            position: pos,
            forward: forward,
            verticalFOVDegrees: Double(cam.fieldOfView),
            aspectRatio: aspect
        )
    }

    func applyStoredCamera(_ stored: StoredCamera, viewSize: CGSize, animated: Bool) {
        guard let cameraNode, let camera = cameraNode.camera else { return }
        let aspect = viewSize.height > 1 ? Double(viewSize.width / viewSize.height) : (4.0 / 3.0)
        let vFov = stored.verticalFOVDegrees(aspectRatio: aspect)

        // Update spherical state so subsequent orbit gestures continue seamlessly from this viewpoint.
        let pos = stored.scenePosition
        let forward = stored.sceneForward
        let center = sceneBounds?.center ?? lastBoundsCenter
        let toCenterX = center.x - Double(pos.x)
        let toCenterY = center.y - Double(pos.y)
        let toCenterZ = center.z - Double(pos.z)
        let proj = toCenterX * forward.x + toCenterY * forward.y + toCenterZ * forward.z
        let dist = proj > 60.0 ? min(Self.maxDistance, proj) : 500.0

        aerialTarget = Vec3(
            x: Double(pos.x) + forward.x * dist,
            y: Double(pos.y) + forward.y * dist,
            z: Double(pos.z) + forward.z * dist
        )
        aerialDistance = dist
        aerialYaw = stored.sceneYaw
        aerialPitch = stored.pitch

        let commit = {
            camera.usesOrthographicProjection = false
            camera.fieldOfView = CGFloat(vFov)
            cameraNode.position = pos
            cameraNode.simdOrientation = stored.sceneOrientation
        }

        if animated {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = Self.transitionDuration
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            commit()
            SCNTransaction.commit()
        } else {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = 0
            commit()
            SCNTransaction.commit()
        }
    }

    private func cameraForward(from node: SCNNode) -> Vec3 {
        let t = node.presentation.simdWorldTransform
        let f = -t.columns.2
        return Vec3(x: Double(f.x), y: Double(f.y), z: Double(f.z))
    }
}
#endif
