#if os(macOS)
import Combine
import Foundation
import CoreGraphics
import RoomcraftCore

@MainActor
final class PlanDragController: ObservableObject {
    @Published var dragPreviewOverrides: [String: PlanPoint] = [:]
    @Published var pendingCommitOverrides: [String: PlanPoint] = [:]
    @Published var dynamicDistances: DynamicWallDistances?

    private var armedPrimaryId: String?
    private var armedMouseDownScreen: CGPoint = .zero
    private var armedAnchorWorld: PlanPoint = PlanPoint(x: 0, y: 0)
    private var armedInitialPositions: [String: PlanPoint] = [:]
    private var pendingSingleSelectId: String?
    private var isDragging = false

    private var committedRevision: Int?

    var activePieceOverrides: [String: PlanPoint] {
        if !dragPreviewOverrides.isEmpty {
            return dragPreviewOverrides
        }
        return pendingCommitOverrides
    }

    func handleRevisionChange(_ newRevision: Int) {
        if let committedRevision, newRevision != committedRevision {
            pendingCommitOverrides = [:]
            self.committedRevision = nil
        }
    }

    func handleMouseDown(
        screenPoint: CGPoint,
        shiftPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        let worldPoint = viewport.worldPoint(for: screenPoint)
        let hitId = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: scene,
            scale: viewport.scale,
            pieceOverrides: activePieceOverrides
        )

        resetArmedState()

        if shiftPressed {
            if let hitId {
                if store.selection.contains(hitId) {
                    store.selection.remove(hitId)
                } else {
                    store.selection.insert(hitId)
                }
            }
            return
        }

        guard let hitId else {
            store.selection = []
            return
        }

        if store.selection.contains(hitId) {
            pendingSingleSelectId = store.selection.count > 1 ? hitId : nil
        } else {
            store.selection = [hitId]
        }

        // Arm drag if the hit element is a piece (furniture, door/window, light, shelf unit)
        if scene.pieces.contains(where: { $0.id == hitId }) {
            var initial: [String: PlanPoint] = [:]
            for piece in scene.pieces where store.selection.contains(piece.id) {
                let current = activePieceOverrides[piece.id] ?? PlanPoint(x: piece.x, y: piece.y)
                initial[piece.id] = current
            }
            armedPrimaryId = hitId
            armedMouseDownScreen = screenPoint
            armedAnchorWorld = worldPoint
            armedInitialPositions = initial
        }
    }

    func handleMouseDragged(
        screenPoint: CGPoint,
        optionPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        guard let primaryId = armedPrimaryId,
              let primaryStart = armedInitialPositions[primaryId],
              let primaryPiece = scene.pieces.first(where: { $0.id == primaryId }) else {
            return
        }

        if !isDragging {
            let screenDist = hypot(screenPoint.x - armedMouseDownScreen.x, screenPoint.y - armedMouseDownScreen.y)
            guard screenDist >= 3.0 else { return }
            isDragging = true
            pendingSingleSelectId = nil
        }

        let worldPoint = viewport.worldPoint(for: screenPoint)
        let rawDx = worldPoint.x - armedAnchorWorld.x
        let rawDy = worldPoint.y - armedAnchorWorld.y

        let rawCenterX = primaryStart.x + rawDx
        let rawCenterY = primaryStart.y + rawDy
        let targetX = optionPressed ? rawCenterX : rawCenterX.rounded()
        let targetY = optionPressed ? rawCenterY : rawCenterY.rounded()

        let dx = targetX - primaryStart.x
        let dy = targetY - primaryStart.y

        var overrides: [String: PlanPoint] = [:]
        for (id, startPos) in armedInitialPositions {
            overrides[id] = PlanPoint(x: startPos.x + dx, y: startPos.y + dy)
        }
        dragPreviewOverrides = overrides

        var movedPrimary = primaryPiece
        movedPrimary.x = targetX
        movedPrimary.y = targetY
        dynamicDistances = PlanGeometryMath.wallDistances(for: movedPrimary, wallOutlines: scene.wallOutlines)
    }

    func handleMouseUp(scene: LevelSceneData, store: HomeStore) {
        if isDragging, !dragPreviewOverrides.isEmpty {
            let movedPositions = dragPreviewOverrides
            let label = moveLabel(for: movedPositions.keys, in: scene)
            committedRevision = store.revision
            pendingCommitOverrides = movedPositions
            dragPreviewOverrides = [:]
            dynamicDistances = nil

            store.apply(label) { doc in
                for (id, pos) in movedPositions {
                    try doc.movePiece(id: id, x: pos.x, y: pos.y)
                }
            }
        } else if let singleId = pendingSingleSelectId {
            store.selection = [singleId]
        }
        resetArmedState()
    }

    @discardableResult
    func moveSelection(dx: Double, dy: Double, scene: LevelSceneData, store: HomeStore) -> Bool {
        let selectedPieces = scene.pieces.filter { store.selection.contains($0.id) }
        guard !selectedPieces.isEmpty else { return false }

        let updates = selectedPieces.map { piece -> (id: String, x: Double, y: Double) in
            let current = activePieceOverrides[piece.id] ?? PlanPoint(x: piece.x, y: piece.y)
            return (piece.id, current.x + dx, current.y + dy)
        }

        let label = moveLabel(for: updates.map(\.id), in: scene)
        store.apply(label) { doc in
            for u in updates {
                try doc.movePiece(id: u.id, x: u.x, y: u.y)
            }
        }
        return true
    }

    @discardableResult
    func rotateSelection90Degrees(scene: LevelSceneData, store: HomeStore) -> Bool {
        let selectedPieces = scene.pieces.filter { store.selection.contains($0.id) }
        guard !selectedPieces.isEmpty else { return false }

        let updates = selectedPieces.map { piece -> (id: String, x: Double, y: Double, angle: Double) in
            let current = activePieceOverrides[piece.id] ?? PlanPoint(x: piece.x, y: piece.y)
            let nextAngle = (piece.angle + .pi / 2.0).truncatingRemainder(dividingBy: 2.0 * .pi)
            return (piece.id, current.x, current.y, nextAngle)
        }

        let label: String
        if updates.count == 1,
           let piece = selectedPieces.first,
           let name = piece.name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            label = "Pivoter \(name)"
        } else if updates.count == 1 {
            label = "Pivoter meuble"
        } else {
            label = "Pivoter \(updates.count) meubles"
        }

        store.apply(label) { doc in
            for u in updates {
                try doc.movePiece(id: u.id, x: u.x, y: u.y, angle: u.angle)
            }
        }
        return true
    }

    private func moveLabel<S: Sequence>(for ids: S, in scene: LevelSceneData) -> String where S.Element == String {
        let idList = Array(ids)
        if idList.count == 1,
           let id = idList.first,
           let piece = scene.pieces.first(where: { $0.id == id }),
           let name = piece.name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return "Déplacer \(name)"
        }
        if idList.count == 1 {
            return "Déplacer meuble"
        }
        return "Déplacer \(idList.count) meubles"
    }

    private func resetArmedState() {
        armedPrimaryId = nil
        armedInitialPositions = [:]
        pendingSingleSelectId = nil
        isDragging = false
    }
}
#endif
