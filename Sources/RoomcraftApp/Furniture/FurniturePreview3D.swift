#if os(macOS)
import AppKit
import SceneKit
import SwiftUI
import RoomcraftCore

struct BakedPartGeometry: Sendable {
    let partId: String
    let vertices: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
    let indices: [UInt32]
    let diffuseRGB: SIMD3<Float>
    let roughness: Double
    let metalness: Double
}

struct BakedFurniturePreview: Sendable {
    let parts: [BakedPartGeometry]
    let size: Vec3
}

enum FurniturePreviewBaker {
    static func bake(recipe: FurnitureRecipe) throws -> BakedFurniturePreview {
        let bounds = try recipe.bounds()
        let size = Vec3(
            x: bounds.max.x - bounds.min.x,
            y: bounds.max.y - bounds.min.y,
            z: bounds.max.z - bounds.min.z
        )

        let (objText, mtlText) = try recipe.bake(mtlFileName: "preview.mtl")
        let mesh = try ObjMesh.parse(objText).triangulated()
        let materials = (try? MtlLibrary.parse(mtlText)) ?? []
        let mtlByName = Dictionary(uniqueKeysWithValues: materials.map { ($0.name, $0) })
        let partsById = Dictionary(uniqueKeysWithValues: recipe.parts.map { ($0.id, $0) })

        var bakedParts: [BakedPartGeometry] = []
        bakedParts.reserveCapacity(mesh.groups.count)

        for group in mesh.groups {
            let part = partsById[group.name]
            let mtl = group.material.flatMap { mtlByName[$0] }

            var vertices: [SIMD3<Float>] = []
            var normals: [SIMD3<Float>] = []
            var indices: [UInt32] = []

            for face in group.faces {
                guard face.vertices.count >= 3 else { continue }
                let i0 = face.vertices[0]
                let i1 = face.vertices[1]
                let i2 = face.vertices[2]

                guard i0.position < mesh.positions.count,
                      i1.position < mesh.positions.count,
                      i2.position < mesh.positions.count else { continue }

                let p0 = mesh.positions[i0.position]
                let p1 = mesh.positions[i1.position]
                let p2 = mesh.positions[i2.position]

                let fallbackNormal = computeFaceNormal(p0, p1, p2)

                for vref in [i0, i1, i2] {
                    let p = mesh.positions[vref.position]
                    let n: Vec3
                    if let nIdx = vref.normal, nIdx < mesh.normals.count {
                        n = mesh.normals[nIdx]
                    } else {
                        n = fallbackNormal
                    }
                    let idx = UInt32(vertices.count)
                    vertices.append(SIMD3<Float>(Float(p.x), Float(p.y), Float(p.z)))
                    normals.append(SIMD3<Float>(Float(n.x), Float(n.y), Float(n.z)))
                    indices.append(idx)
                }
            }

            let diffuseRGB: SIMD3<Float>
            if let kd = mtl?.diffuse {
                diffuseRGB = SIMD3<Float>(Float(kd.x), Float(kd.y), Float(kd.z))
            } else if let hex = part?.material.color {
                let c = FurnitureColor.nsColor(from: hex).usingColorSpace(.sRGB) ?? NSColor.lightGray
                diffuseRGB = SIMD3<Float>(Float(c.redComponent), Float(c.greenComponent), Float(c.blueComponent))
            } else {
                diffuseRGB = SIMD3<Float>(0.75, 0.75, 0.75)
            }

            bakedParts.append(BakedPartGeometry(
                partId: group.name,
                vertices: vertices,
                normals: normals,
                indices: indices,
                diffuseRGB: diffuseRGB,
                roughness: part?.material.roughness ?? 0.6,
                metalness: part?.material.metalness ?? 0.0
            ))
        }

        return BakedFurniturePreview(parts: bakedParts, size: size)
    }

    private static func computeFaceNormal(_ a: Vec3, _ b: Vec3, _ c: Vec3) -> Vec3 {
        let ux = b.x - a.x
        let uy = b.y - a.y
        let uz = b.z - a.z
        let vx = c.x - a.x
        let vy = c.y - a.y
        let vz = c.z - a.z
        let nx = uy * vz - uz * vy
        let ny = uz * vx - ux * vz
        let nz = ux * vy - uy * vx
        let len = sqrt(nx * nx + ny * ny + nz * nz)
        guard len > 1e-8 else { return Vec3(x: 0, y: 1, z: 0) }
        return Vec3(x: nx / len, y: ny / len, z: nz / len)
    }
}

@MainActor
final class FurnitureSnapshotBridge: ObservableObject {
    weak var rootView: NSView?
    weak var scnView: SCNView?

    func captureWindowImage() -> NSImage? {
        guard let rootView else { return nil }
        let bounds = rootView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }

        guard let rep = rootView.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        rootView.cacheDisplay(in: bounds, to: rep)

        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)

        if let scnView, scnView.window === rootView.window, !scnView.isHidden {
            let scnImage = scnView.snapshot()
            let rectInRoot = scnView.convert(scnView.bounds, to: rootView)
            image.lockFocus()
            scnImage.draw(in: rectInRoot, from: NSRect(origin: .zero, size: scnImage.size), operation: .sourceOver, fraction: 1.0)
            image.unlockFocus()
        }

        return image
    }
}

struct FurnitureSceneView: NSViewRepresentable {
    let preview: BakedFurniturePreview?
    let selectedPartId: String?
    let onSelectPart: (String?) -> Void
    let snapshotBridge: FurnitureSnapshotBridge

    func makeCoordinator() -> Coordinator {
        Coordinator(onSelectPart: onSelectPart)
    }

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .windowBackgroundColor
        view.autoresizingMask = [.width, .height]
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = false

        let scene = SCNScene()
        scene.background.contents = NSColor.windowBackgroundColor
        setupEnvironment(in: scene, coordinator: context.coordinator)
        view.scene = scene
        view.pointOfView = context.coordinator.cameraNode

        let click = NSClickGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleClick(_:)))
        view.addGestureRecognizer(click)

        context.coordinator.scnView = view
        snapshotBridge.scnView = view
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        nsView.backgroundColor = .windowBackgroundColor
        context.coordinator.onSelectPart = onSelectPart
        snapshotBridge.scnView = nsView
        context.coordinator.updateGeometry(preview: preview, selectedPartId: selectedPartId)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SCNView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 400, height: 400))
    }

    private func setupEnvironment(in scene: SCNScene, coordinator: Coordinator) {
        let floor = SCNFloor()
        floor.reflectivity = 0.04
        floor.firstMaterial?.diffuse.contents = NSColor(white: 0.90, alpha: 1.0)
        floor.firstMaterial?.roughness.contents = NSNumber(value: 0.9)
        let floorNode = SCNNode(geometry: floor)
        floorNode.name = "__floor__"
        scene.rootNode.addChildNode(floorNode)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 420
        ambient.light?.color = NSColor(white: 0.98, alpha: 1.0)
        scene.rootNode.addChildNode(ambient)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .directional
        keyLight.light?.intensity = 750
        keyLight.light?.castsShadow = true
        keyLight.light?.shadowSampleCount = 8
        keyLight.light?.shadowRadius = 4
        keyLight.position = SCNVector3(180, 260, 220)
        keyLight.look(at: SCNVector3(0, 40, 0))
        scene.rootNode.addChildNode(keyLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .directional
        fillLight.light?.intensity = 320
        fillLight.position = SCNVector3(-180, 140, -160)
        fillLight.look(at: SCNVector3(0, 40, 0))
        scene.rootNode.addChildNode(fillLight)

        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.zNear = 1
        cameraNode.camera?.zFar = 5000
        cameraNode.camera?.automaticallyAdjustsZRange = true
        cameraNode.position = SCNVector3(140, 120, 180)
        cameraNode.look(at: SCNVector3(0, 50, 0))
        scene.rootNode.addChildNode(cameraNode)
        coordinator.cameraNode = cameraNode

        let container = SCNNode()
        container.name = "__furniture_container__"
        scene.rootNode.addChildNode(container)
        coordinator.furnitureContainer = container
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var scnView: SCNView?
        var cameraNode: SCNNode?
        var furnitureContainer: SCNNode?
        var onSelectPart: (String?) -> Void
        private var hasFramedCamera = false
        private var lastPartCount = 0

        init(onSelectPart: @escaping (String?) -> Void) {
            self.onSelectPart = onSelectPart
        }

        func updateGeometry(preview: BakedFurniturePreview?, selectedPartId: String?) {
            guard let container = furnitureContainer else { return }
            for child in container.childNodes {
                child.removeFromParentNode()
            }

            guard let preview, !preview.parts.isEmpty else {
                lastPartCount = 0
                return
            }

            container.position = SCNVector3(
                CGFloat(-preview.size.x * 0.5),
                0,
                CGFloat(-preview.size.z * 0.5)
            )

            for part in preview.parts {
                guard !part.vertices.isEmpty, !part.indices.isEmpty else { continue }
                let scnVertices = part.vertices.map { SCNVector3(CGFloat($0.x), CGFloat($0.y), CGFloat($0.z)) }
                let scnNormals = part.normals.map { SCNVector3(CGFloat($0.x), CGFloat($0.y), CGFloat($0.z)) }

                let vSource = SCNGeometrySource(vertices: scnVertices)
                let nSource = SCNGeometrySource(normals: scnNormals)
                let element = SCNGeometryElement(indices: part.indices, primitiveType: .triangles)

                let geometry = SCNGeometry(sources: [vSource, nSource], elements: [element])
                let material = SCNMaterial()
                material.lightingModel = .physicallyBased
                material.diffuse.contents = NSColor(
                    srgbRed: CGFloat(part.diffuseRGB.x),
                    green: CGFloat(part.diffuseRGB.y),
                    blue: CGFloat(part.diffuseRGB.z),
                    alpha: 1.0
                )
                material.roughness.contents = NSNumber(value: max(0.0, min(1.0, part.roughness)))
                material.metalness.contents = NSNumber(value: max(0.0, min(1.0, part.metalness)))

                if part.partId == selectedPartId {
                    material.emission.contents = NSColor.controlAccentColor.withAlphaComponent(0.35)
                } else {
                    material.emission.contents = NSColor.black
                }

                geometry.materials = [material]

                let node = SCNNode(geometry: geometry)
                node.name = part.partId
                container.addChildNode(node)
            }

            if !hasFramedCamera || (lastPartCount == 0 && !preview.parts.isEmpty) {
                frameCamera(for: preview.size)
                hasFramedCamera = true
            }
            lastPartCount = preview.parts.count
        }

        private func frameCamera(for size: Vec3) {
            guard let cameraNode else { return }
            let maxDim = max(40.0, max(size.x, max(size.y, size.z)))
            let dist = maxDim * 1.75
            let targetY = size.y * 0.45
            cameraNode.position = SCNVector3(CGFloat(dist * 0.7), CGFloat(targetY + dist * 0.45), CGFloat(dist * 0.9))
            cameraNode.look(at: SCNVector3(0, CGFloat(targetY), 0))
            if let scnView {
                scnView.defaultCameraController.target = SCNVector3(0, CGFloat(targetY), 0)
            }
        }

        @objc func handleClick(_ recognizer: NSClickGestureRecognizer) {
            guard let scnView else { return }
            let location = recognizer.location(in: scnView)
            let hits = scnView.hitTest(location, options: [
                .searchMode: SCNHitTestSearchMode.closest.rawValue
            ])
            for hit in hits {
                if let name = hit.node.name, name != "__floor__", name != "__furniture_container__" {
                    onSelectPart(name)
                    return
                }
            }
        }
    }
}

struct FurnitureCenterPreviewPane: View {
    @ObservedObject var model: FurnitureEditorModel
    let snapshotBridge: FurnitureSnapshotBridge

    @State private var bakedPreview: BakedFurniturePreview?
    @State private var dimensionHeader: String = "L 0,0 × H 0,0 × P 0,0 cm"

    var body: some View {
        ZStack(alignment: .top) {
            FurnitureSceneView(
                preview: bakedPreview,
                selectedPartId: model.selectedPartId,
                onSelectPart: { partId in
                    model.selectedPartId = partId
                },
                snapshotBridge: snapshotBridge
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(dimensionHeader)
                .font(.system(.callout, design: .monospaced).weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, 12)
        }
        .task(id: model.recipe) {
            let currentRecipe = model.recipe
            if currentRecipe.parts.isEmpty {
                bakedPreview = nil
                dimensionHeader = "L 0,0 × H 0,0 × P 0,0 cm"
                return
            }

            let result = await Task.detached(priority: .userInitiated) { () -> Result<BakedFurniturePreview, Error> in
                do {
                    return .success(try FurniturePreviewBaker.bake(recipe: currentRecipe))
                } catch {
                    return .failure(error)
                }
            }.value

            guard !Task.isCancelled else { return }
            switch result {
            case .success(let preview):
                bakedPreview = preview
                let minVec = Vec3(x: 0, y: 0, z: 0)
                dimensionHeader = FurnitureNumberFormat.formatDimensionHeader(min: minVec, max: preview.size)
            case .failure(let error):
                model.errorMessage = FurnitureLocalization.message(for: error, recipe: currentRecipe)
            }
        }
    }
}
#endif
