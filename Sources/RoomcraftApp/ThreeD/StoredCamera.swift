#if os(macOS)
import Foundation
import RoomcraftCore
import SceneKit
import simd

/// SH3D stored camera (<camera attribute="storedCamera" .../> in Home.xml).
struct StoredCamera: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var x: Double           // plan X (cm)
    var y: Double           // plan Y (cm, SceneKit Z)
    var z: Double           // elevation (cm, SceneKit Y)
    var yaw: Double         // SH3D radians (0 = +Z South, pi = -Z North)
    var pitch: Double       // SH3D radians (positive = looking down)
    var fieldOfView: Double // SH3D horizontal FOV in radians

    static let defaultHorizontalFOV: Double = 63.0 * .pi / 180.0

    var scenePosition: SCNVector3 {
        SCNVector3(x, z, y)
    }

    var sceneYaw: Double {
        .pi - yaw
    }

    var scenePitch: Double {
        -pitch
    }

    var sceneForward: Vec3 {
        let cosP = cos(pitch)
        return Vec3(
            x: -cosP * sin(yaw),
            y: -sin(pitch),
            z: cosP * cos(yaw)
        )
    }

    var sceneOrientation: simd_quatf {
        let qY = simd_quatf(angle: Float(sceneYaw), axis: SIMD3<Float>(0, 1, 0))
        let qX = simd_quatf(angle: Float(scenePitch), axis: SIMD3<Float>(1, 0, 0))
        return qY * qX
    }

    func verticalFOVDegrees(aspectRatio: Double) -> Double {
        let safeAspect = max(0.2, aspectRatio)
        let hFov = fieldOfView > 1e-4 ? fieldOfView : Self.defaultHorizontalFOV
        let vFovRad = 2.0 * atan(tan(hFov * 0.5) / safeAspect)
        return min(120.0, max(10.0, vFovRad * 180.0 / .pi))
    }

    static func fromSceneCamera(
        id: String = "camera-" + UUID().uuidString.lowercased(),
        name: String,
        position: SCNVector3,
        forward: Vec3,
        verticalFOVDegrees: Double,
        aspectRatio: Double
    ) -> StoredCamera {
        let len = sqrt(forward.x * forward.x + forward.y * forward.y + forward.z * forward.z)
        let fx = len > 1e-8 ? forward.x / len : 0
        let fy = len > 1e-8 ? forward.y / len : 0
        let fz = len > 1e-8 ? forward.z / len : -1

        let clampedFy = min(1.0, max(-1.0, fy))
        let pitch = asin(-clampedFy)
        var yaw = atan2(-fx, fz)
        if yaw < 0 { yaw += 2.0 * .pi }

        let safeAspect = max(0.2, aspectRatio)
        let vFovRad = min(120.0, max(10.0, verticalFOVDegrees)) * .pi / 180.0
        let hFovRad = 2.0 * atan(tan(vFovRad * 0.5) * safeAspect)

        return StoredCamera(
            id: id,
            name: name,
            x: Double(position.x),
            y: Double(position.z),
            z: Double(position.y),
            yaw: yaw,
            pitch: pitch,
            fieldOfView: hFovRad
        )
    }

    // MARK: - Home.xml persistence

    static func readAll(from document: XDocument) -> [StoredCamera] {
        var result: [StoredCamera] = []
        for el in document.root.childElements {
            guard el.name == "camera" || el.name == "observerCamera" else { continue }
            guard el.attribute("attribute") == "storedCamera" else { continue }
            guard let x = sh3dParseNumber(el.attribute("x")),
                  let y = sh3dParseNumber(el.attribute("y")),
                  let z = sh3dParseNumber(el.attribute("z")),
                  let yaw = sh3dParseNumber(el.attribute("yaw")),
                  let pitch = sh3dParseNumber(el.attribute("pitch")) else {
                continue
            }
            let fov = sh3dParseNumber(el.attribute("fieldOfView")) ?? defaultHorizontalFOV
            let id = el.attribute("id") ?? "camera-idx-\(result.count)"
            let name = el.attribute("name") ?? "Point de vue \(result.count + 1)"
            result.append(StoredCamera(
                id: id,
                name: name,
                x: x,
                y: y,
                z: z,
                yaw: yaw,
                pitch: pitch,
                fieldOfView: fov
            ))
        }
        return result
    }

    func toXElement() -> XElement {
        let timeMs = Self.utcMiddayTimestampMs()
        return XElement(
            name: "camera",
            attributes: [
                XAttribute("attribute", "storedCamera"),
                XAttribute("id", id),
                XAttribute("name", name),
                XAttribute("lens", "PINHOLE"),
                XAttribute("x", sh3dNumber(x)),
                XAttribute("y", sh3dNumber(y)),
                XAttribute("z", sh3dNumber(z)),
                XAttribute("yaw", sh3dNumber(yaw)),
                XAttribute("pitch", sh3dNumber(pitch)),
                XAttribute("fieldOfView", sh3dNumber(fieldOfView)),
                XAttribute("time", String(timeMs))
            ]
        )
    }

    static func insert(_ camera: StoredCamera, into document: inout XDocument) {
        let element = camera.toXElement()
        var insertIndex: Int?
        for (idx, node) in document.root.children.enumerated() {
            if case .element(let el) = node, el.name == "camera" || el.name == "observerCamera" {
                insertIndex = idx + 1
            }
        }
        if let insertIndex {
            document.root.children.insert(.element(element), at: insertIndex)
            return
        }
        let earlyTargets = Set(["level", "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit", "furnitureGroup", "wall", "room"])
        if let beforeIdx = document.root.children.firstIndex(where: { node in
            if case .element(let el) = node { return earlyTargets.contains(el.name) }
            return false
        }) {
            document.root.children.insert(.element(element), at: beforeIdx)
        } else {
            document.root.children.append(.element(element))
        }
    }

    static func remove(id: String, name: String, from document: inout XDocument) {
        if let idx = document.root.children.firstIndex(where: { node in
            if case .element(let el) = node {
                return (el.name == "camera" || el.name == "observerCamera")
                    && el.attribute("attribute") == "storedCamera"
                    && el.attribute("id") == id
            }
            return false
        }) {
            document.root.children.remove(at: idx)
            return
        }
        // Fallback for legacy stored cameras lacking an id attribute
        if let idx = document.root.children.firstIndex(where: { node in
            if case .element(let el) = node {
                return (el.name == "camera" || el.name == "observerCamera")
                    && el.attribute("attribute") == "storedCamera"
                    && el.attribute("id") == nil
                    && el.attribute("name") == name
            }
            return false
        }) {
            document.root.children.remove(at: idx)
        }
    }

    private static func utcMiddayTimestampMs() -> Int64 {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let now = Date()
        var comps = calendar.dateComponents([.year, .month, .day], from: now)
        comps.hour = 12
        comps.minute = 0
        comps.second = 0
        let midday = calendar.date(from: comps) ?? now
        return Int64((midday.timeIntervalSince1970 * 1000.0).rounded())
    }
}
#endif
