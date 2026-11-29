#if os(macOS)
import AppKit
import RoomcraftCore
import SceneKit

/// Sendable output of background scene construction ready for MainActor SceneKit instantiation.
struct SceneBuildPayload: Sendable {
    struct Bounds: Sendable {
        var min: Vec3
        var max: Vec3

        var center: Vec3 {
            Vec3(
                x: (min.x + max.x) * 0.5,
                y: (min.y + max.y) * 0.5,
                z: (min.z + max.z) * 0.5
            )
        }

        var size: Vec3 {
            Vec3(
                x: max.x - min.x,
                y: max.y - min.y,
                z: max.z - min.z
            )
        }
    }

    var parts: [ScenePart]
    var textures: [String: Data]
    var bounds: Bounds?
    var minFloorElevation: Double
}

/// Live SceneKit node hierarchy and lookups produced on the MainActor.
@MainActor
final class BuiltScene {
    let rootNode: SCNNode
    let elementNodes: [String: SCNNode]
    let groupNodes: [String: [SCNNode]]
    let pieceGroupPaths: [String: [String]]
    let ceilingNodes: [SCNNode]
    let levelTaggedNodes: [(level: String?, node: SCNNode)]
    let elementMaterials: [String: [SCNMaterial]]
    let lightNodes: [String: SCNNode]
    let bounds: SceneBuildPayload.Bounds?
    let minFloorElevation: Double

    init(
        rootNode: SCNNode,
        elementNodes: [String: SCNNode],
        groupNodes: [String: [SCNNode]] = [:],
        pieceGroupPaths: [String: [String]] = [:],
        ceilingNodes: [SCNNode],
        levelTaggedNodes: [(level: String?, node: SCNNode)],
        elementMaterials: [String: [SCNMaterial]],
        lightNodes: [String: SCNNode],
        bounds: SceneBuildPayload.Bounds?,
        minFloorElevation: Double
    ) {
        self.rootNode = rootNode
        self.elementNodes = elementNodes
        self.groupNodes = groupNodes
        self.pieceGroupPaths = pieceGroupPaths
        self.ceilingNodes = ceilingNodes
        self.levelTaggedNodes = levelTaggedNodes
        self.elementMaterials = elementMaterials
        self.lightNodes = lightNodes
        self.bounds = bounds
        self.minFloorElevation = minFloorElevation
    }

    func nodes(for id: String) -> [SCNNode] {
        if let node = elementNodes[id] {
            return [node]
        }
        return groupNodes[id] ?? []
    }
}

enum SceneKitBridge {
    /// Builds SceneParts and extracts needed texture bytes off the MainActor.
    static func preparePayload(
        document: Sh3dDocument,
        snapshot: HomeSnapshot
    ) async throws -> SceneBuildPayload {
        try await Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let parts = try SceneBuilder.build(document)
            try Task.checkCancellation()

            var textures: [String: Data] = [:]
            var minX = Double.infinity
            var minY = Double.infinity
            var minZ = Double.infinity
            var maxX = -Double.infinity
            var maxY = -Double.infinity
            var maxZ = -Double.infinity
            var hasPoints = false

            for part in parts {
                if let entry = part.material.textureEntry,
                   textures[entry] == nil,
                   let data = document.archive[entry] {
                    textures[entry] = data
                }
                for p in part.mesh.positions {
                    hasPoints = true
                    if p.x < minX { minX = p.x }
                    if p.y < minY { minY = p.y }
                    if p.z < minZ { minZ = p.z }
                    if p.x > maxX { maxX = p.x }
                    if p.y > maxY { maxY = p.y }
                    if p.z > maxZ { maxZ = p.z }
                }
            }

            let bounds = hasPoints
                ? SceneBuildPayload.Bounds(
                    min: Vec3(x: minX, y: minY, z: minZ),
                    max: Vec3(x: maxX, y: maxY, z: maxZ)
                )
                : nil

            let minFloorElevation = snapshot.levels.map(\.elevation).min() ?? 0.0
            return SceneBuildPayload(
                parts: parts,
                textures: textures,
                bounds: bounds,
                minFloorElevation: minFloorElevation
            )
        }.value
    }

    /// Instantiates the SceneKit node tree on the MainActor from a prepared payload.
    @MainActor
    static func buildScene(
        from payload: SceneBuildPayload,
        snapshot: HomeSnapshot,
        includeOmniLights: Bool = false
    ) -> BuiltScene {
        let rootNode = SCNNode()
        rootNode.name = "sceneContent"

        let levelsById = Dictionary(uniqueKeysWithValues: snapshot.levels.map { ($0.id, $0) })
        let piecesById = Dictionary(uniqueKeysWithValues: snapshot.pieces.map { ($0.id, $0) })

        var decodedImages: [String: NSImage] = [:]
        for (entry, data) in payload.textures {
            if let image = NSImage(data: data) {
                decodedImages[entry] = image
            }
        }

        var elementNodes: [String: SCNNode] = [:]
        var elementOffsetNodes: [String: SCNNode] = [:]
        var ceilingNodes: [SCNNode] = []
        var levelTaggedNodes: [(level: String?, node: SCNNode)] = []
        var elementMaterials: [String: [SCNMaterial]] = [:]

        for part in payload.parts {
            guard let geometry = makeGeometry(from: part, images: decodedImages) else {
                continue
            }

            let elementNode: SCNNode
            let containerNode: SCNNode
            if let existing = elementNodes[part.elementId],
               let existingContainer = elementOffsetNodes[part.elementId] {
                elementNode = existing
                containerNode = existingContainer
            } else {
                elementNode = SCNNode()
                elementNode.name = part.elementId

                // Doors/windows pivot around the left edge of their floor footprint.
                if let piece = piecesById[part.elementId], piece.kind == .doorOrWindow {
                    let hinge = doorHingePosition(piece: piece)
                    elementNode.position = SCNVector3(hinge.x, 0, hinge.z)
                    let offsetNode = SCNNode()
                    offsetNode.position = SCNVector3(-hinge.x, 0, -hinge.z)
                    elementNode.addChildNode(offsetNode)
                    containerNode = offsetNode
                } else {
                    containerNode = elementNode
                }

                elementNodes[part.elementId] = elementNode
                elementOffsetNodes[part.elementId] = containerNode
                rootNode.addChildNode(elementNode)
            }

            let partNode = SCNNode(geometry: geometry)
            partNode.name = "\(part.kind.rawValue)_\(part.elementId)"
            containerNode.addChildNode(partNode)

            if part.kind == .ceiling {
                ceilingNodes.append(partNode)
            }
            levelTaggedNodes.append((level: part.level, node: partNode))

            if let material = geometry.firstMaterial {
                elementMaterials[part.elementId, default: []].append(material)
            }
        }

        var lightNodes: [String: SCNNode] = [:]
        if includeOmniLights {
            for piece in snapshot.pieces where piece.kind == .light && piece.visible {
                let baseElevation = piece.level.flatMap { levelsById[$0]?.elevation } ?? 0.0
                let lightY = baseElevation + piece.elevation + piece.height * 0.5
                let light = SCNLight()
                light.type = .omni
                light.intensity = 0
                light.attenuationStartDistance = 40
                light.attenuationEndDistance = 850
                light.color = piece.color.map { nsColor(fromRGB: $0) }
                    ?? NSColor(srgbRed: 1.0, green: 0.95, blue: 0.85, alpha: 1.0)

                let lightNode = SCNNode()
                lightNode.name = "omni_\(piece.id)"
                lightNode.position = SCNVector3(piece.x, lightY, piece.y)
                lightNode.light = light
                rootNode.addChildNode(lightNode)
                lightNodes[piece.id] = lightNode
            }
        }

        var groupNodes: [String: [SCNNode]] = [:]
        var pieceGroupPaths: [String: [String]] = [:]
        for piece in snapshot.pieces where !piece.groupPath.isEmpty {
            pieceGroupPaths[piece.id] = piece.groupPath
            if let node = elementNodes[piece.id] {
                for groupId in piece.groupPath {
                    groupNodes[groupId, default: []].append(node)
                }
            }
        }

        return BuiltScene(
            rootNode: rootNode,
            elementNodes: elementNodes,
            groupNodes: groupNodes,
            pieceGroupPaths: pieceGroupPaths,
            ceilingNodes: ceilingNodes,
            levelTaggedNodes: levelTaggedNodes,
            elementMaterials: elementMaterials,
            lightNodes: lightNodes,
            bounds: payload.bounds,
            minFloorElevation: payload.minFloorElevation
        )
    }

    static func doorHingePosition(piece: HomePiece) -> (x: Double, z: Double) {
        let halfW = piece.width * 0.5
        let hx = piece.x - halfW * cos(piece.angle)
        let hz = piece.y - halfW * sin(piece.angle)
        return (hx, hz)
    }

    static func nsColor(fromRGB rgb: UInt32) -> NSColor {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    static func skyGradientImage(size: CGSize = CGSize(width: 16, height: 512)) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        let top = NSColor(srgbRed: 0.48, green: 0.72, blue: 0.95, alpha: 1.0)
        let bottom = NSColor(srgbRed: 0.90, green: 0.95, blue: 0.99, alpha: 1.0)
        if let gradient = NSGradient(starting: bottom, ending: top) {
            gradient.draw(in: NSRect(origin: .zero, size: size), angle: 90)
        }
        image.unlockFocus()
        return image
    }

    static func makeFloorNode(elevation: Double) -> SCNNode {
        let floor = SCNFloor()
        floor.reflectivity = 0.0
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = NSColor(srgbRed: 0.88, green: 0.89, blue: 0.90, alpha: 1.0)
        mat.roughness.contents = NSNumber(value: 0.95)
        floor.firstMaterial = mat

        let node = SCNNode(geometry: floor)
        node.name = "infiniteFloor"
        node.position = SCNVector3(0, elevation - 0.5, 0)
        return node
    }

    static func elementId(forHitNode node: SCNNode?, knownIds: Set<String>) -> String? {
        var current = node
        while let candidate = current {
            if let name = candidate.name, knownIds.contains(name) {
                return name
            }
            current = candidate.parent
        }
        return nil
    }

    static func raycastInteractiveElement(
        in root: SCNNode,
        eye: Vec3,
        forward: Vec3,
        maxDistance: Double,
        knownIds: Set<String>
    ) -> String? {
        guard !knownIds.isEmpty else { return nil }
        let p0 = SCNVector3(eye.x, eye.y, eye.z)
        let p1 = SCNVector3(
            eye.x + forward.x * maxDistance,
            eye.y + forward.y * maxDistance,
            eye.z + forward.z * maxDistance
        )
        let options: [String: Any] = [
            SCNHitTestOption.searchMode.rawValue: SCNHitTestSearchMode.closest.rawValue,
            SCNHitTestOption.ignoreHiddenNodes.rawValue: true
        ]
        let hits = root.hitTestWithSegment(from: p0, to: p1, options: options)
        for hit in hits {
            if let id = elementId(forHitNode: hit.node, knownIds: knownIds) {
                return id
            }
        }
        return nil
    }

    @MainActor
    static func snapshotProvider(for scnView: SCNView) -> () -> NSImage? {
        let box = WeakSCNViewBox(scnView)
        return {
            MainActor.assumeIsolated {
                UncheckedImageBox(image: box.view?.snapshot())
            }.image
        }
    }

    private final class WeakSCNViewBox: @unchecked Sendable {
        weak var view: SCNView?
        init(_ view: SCNView) { self.view = view }
    }

    private struct UncheckedImageBox: @unchecked Sendable {
        let image: NSImage?
    }

    private static func makeGeometry(from part: ScenePart, images: [String: NSImage]) -> SCNGeometry? {
        let mesh = part.mesh
        guard !mesh.positions.isEmpty, !mesh.indices.isEmpty else { return nil }

        let vertices = mesh.positions.map { SCNVector3($0.x, $0.y, $0.z) }
        var sources: [SCNGeometrySource] = [
            SCNGeometrySource(vertices: vertices)
        ]

        if mesh.normals.count == mesh.positions.count {
            let normals = mesh.normals.map { SCNVector3($0.x, $0.y, $0.z) }
            sources.append(SCNGeometrySource(normals: normals))
        }

        if part.uvs.count == mesh.positions.count, !part.uvs.isEmpty {
            let coords = part.uvs.map { CGPoint(x: $0.u, y: 1.0 - $0.v) }
            sources.append(SCNGeometrySource(textureCoordinates: coords))
        }

        let element = SCNGeometryElement(indices: mesh.indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: sources, elements: [element])

        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.roughness.contents = NSNumber(value: 0.8)

        if let entry = part.material.textureEntry, let image = images[entry] {
            material.diffuse.contents = image
            material.diffuse.wrapS = .repeat
            material.diffuse.wrapT = .repeat
        } else {
            material.diffuse.contents = nsColor(fromRGB: part.material.color)
        }

        if part.material.opacity < 1.0 {
            material.transparency = CGFloat(max(0.0, part.material.opacity))
            material.transparencyMode = .aOne
        }

        geometry.materials = [material]
        return geometry
    }
}
#endif
