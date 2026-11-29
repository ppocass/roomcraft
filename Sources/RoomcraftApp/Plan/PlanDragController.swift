#if os(macOS)
import AppKit
import Combine
import Foundation
import CoreGraphics
import RoomcraftCore

@MainActor
final class PlanDragController: ObservableObject {
    @Published var piecePreviewOverrides: [String: PieceOverride] = [:]
    @Published var pendingPieceOverrides: [String: PieceOverride] = [:]

    @Published var wallPreviewOverrides: [String: WallEndpointOverride] = [:]
    @Published var pendingWallOverrides: [String: WallEndpointOverride] = [:]

    @Published var roomPreviewOverrides: [String: [PlanPoint]] = [:]
    @Published var pendingRoomOverrides: [String: [PlanPoint]] = [:]

    @Published var dynamicDistances: DynamicWallDistances?
    @Published var snapGuides: [SnapGuide] = []
    @Published var ghostPieces: [HomePiece] = []
    @Published var valueBubble: PlanValueBubble?

    private var armedPrimaryId: String?
    private var armedMouseDownScreen: CGPoint = .zero
    private var armedAnchorWorld: PlanPoint = PlanPoint(x: 0, y: 0)
    private var armedInitialPieces: [String: PieceOverride] = [:]
    private var pendingSingleSelectId: String?
    private var isDragging = false

    private var armedHandle: PlanHandleKind?
    private var armedInitialWallOverrides: [String: WallEndpointOverride] = [:]
    private var armedJoinedWallEndpointIsStart: [String: Bool] = [:]
    private var armedInitialRoomPoints: [PlanPoint] = []

    private var isOptionDuplicateDrag = false
    private var duplicateDelta: PlanPoint = PlanPoint(x: 0, y: 0)
    private var duplicateSnappedAngle: Double?
    private var duplicateSnappedDepth: Double?

    private var lastDragScreenPoint: CGPoint?
    private var lastShiftPressed = false
    private var lastOptionPressed = false
    private var lastCommandPressed = false

    private var isTwoFingerRotating = false
    private var rotateInitialPieces: [String: PieceOverride] = [:]
    private var accumulatedRotateRadians: Double = 0.0

    private var committedRevision: Int?

    private var lastClipboardXML: String?
    private var pasteChainCount: Int = 0
    private static let clipboardPasteboardType = NSPasteboard.PasteboardType("com.roomcraft.clipboard-fragment")

    var activePieceOverrides: [String: PieceOverride] {
        piecePreviewOverrides.isEmpty ? pendingPieceOverrides : piecePreviewOverrides
    }

    var activeWallOverrides: [String: WallEndpointOverride] {
        wallPreviewOverrides.isEmpty ? pendingWallOverrides : wallPreviewOverrides
    }

    var activeRoomOverrides: [String: [PlanPoint]] {
        roomPreviewOverrides.isEmpty ? pendingRoomOverrides : roomPreviewOverrides
    }

    var isInteractionInProgress: Bool {
        armedPrimaryId != nil || armedHandle != nil || isTwoFingerRotating
    }

    func handleRevisionChange(_ newRevision: Int) {
        if let committedRevision, newRevision != committedRevision {
            pendingPieceOverrides = [:]
            pendingWallOverrides = [:]
            pendingRoomOverrides = [:]
            self.committedRevision = nil
        }
    }

    func clearPendingOverridesOnError() {
        pendingPieceOverrides = [:]
        pendingWallOverrides = [:]
        pendingRoomOverrides = [:]
    }

    func cancelActiveGesture() {
        piecePreviewOverrides = [:]
        wallPreviewOverrides = [:]
        roomPreviewOverrides = [:]
        dynamicDistances = nil
        snapGuides = []
        ghostPieces = []
        valueBubble = nil
        isTwoFingerRotating = false
        rotateInitialPieces = [:]
        accumulatedRotateRadians = 0.0
        resetArmedState()
    }

    // MARK: - Mouse Down / Drag / Up

    enum MouseDownResult {
        case none
        case openEditSheet(PlanEditableElement)
    }

    func handleMouseDown(
        screenPoint: CGPoint,
        clickCount: Int,
        shiftPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData,
        store: HomeStore
    ) -> MouseDownResult {
        let worldPoint = viewport.worldPoint(for: screenPoint)
        resetArmedState()

        if clickCount >= 2 && !shiftPressed {
            if let hitId = PlanGeometryMath.hitTest(
                worldPoint: worldPoint,
                scene: scene,
                scale: viewport.scale,
                pieceOverrides: activePieceOverrides
            ) {
                store.selection = [hitId]
                if let editable = editableElement(for: hitId, in: scene) {
                    return .openEditSheet(editable)
                }
            }
            return .none
        }

        // 1. Handle hit-test takes priority when a single element is selected
        if !shiftPressed,
           let handle = PlanGeometryMath.hitTestHandle(
               screenPoint: screenPoint,
               selection: store.selection,
               scene: scene,
               viewport: viewport,
               pieceOverrides: activePieceOverrides
           ) {
            armHandleDrag(handle, screenPoint: screenPoint, worldPoint: worldPoint, scene: scene)
            return .none
        }

        // 2. Body hit-test
        let hitId = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: scene,
            scale: viewport.scale,
            pieceOverrides: activePieceOverrides
        )

        if shiftPressed {
            if let hitId {
                if store.selection.contains(hitId) {
                    store.selection.remove(hitId)
                } else {
                    store.selection.insert(hitId)
                }
            }
            return .none
        }

        guard let hitId else {
            store.selection = []
            return .none
        }

        if store.selection.contains(hitId) {
            pendingSingleSelectId = store.selection.count > 1 ? hitId : nil
        } else {
            store.selection = [hitId]
        }

        if scene.pieces.contains(where: { $0.id == hitId }) {
            var initial: [String: PieceOverride] = [:]
            for piece in scene.pieces where store.selection.contains(piece.id) {
                initial[piece.id] = activePieceOverrides[piece.id] ?? PieceOverride(from: piece)
            }
            armedPrimaryId = hitId
            armedMouseDownScreen = screenPoint
            armedAnchorWorld = worldPoint
            armedInitialPieces = initial
        }

        return .none
    }

    private func armHandleDrag(
        _ handle: PlanHandleKind,
        screenPoint: CGPoint,
        worldPoint: PlanPoint,
        scene: LevelSceneData
    ) {
        armedHandle = handle
        armedMouseDownScreen = screenPoint
        armedAnchorWorld = worldPoint

        switch handle {
        case .pieceRotate(let id), .pieceElevation(let id), .pieceHeight(let id), .pieceResize(let id):
            if let piece = scene.pieces.first(where: { $0.id == id }) {
                armedInitialPieces = [id: activePieceOverrides[id] ?? PieceOverride(from: piece)]
            }
        case .wallStart(let id), .wallEnd(let id):
            guard let wall = scene.walls.first(where: { $0.id == id }) else { return }
            let isStart = if case .wallStart = handle { true } else { false }
            let targetPoint = isStart ? wall.start : wall.end
            let joinedId = isStart ? wall.wallAtStart : wall.wallAtEnd

            var wallInits: [String: WallEndpointOverride] = [
                wall.id: activeWallOverrides[wall.id] ?? WallEndpointOverride(start: wall.start, end: wall.end)
            ]
            var joinedIsStart: [String: Bool] = [:]

            for other in scene.walls where other.id != wall.id {
                let referencesWall = other.wallAtStart == wall.id || other.wallAtEnd == wall.id || other.id == joinedId
                guard referencesWall else { continue }
                let ov = activeWallOverrides[other.id] ?? WallEndpointOverride(start: other.start, end: other.end)
                let distStart = hypot(ov.start.x - targetPoint.x, ov.start.y - targetPoint.y)
                let distEnd = hypot(ov.end.x - targetPoint.x, ov.end.y - targetPoint.y)
                if other.wallAtStart == wall.id || (other.id == joinedId && distStart <= distEnd && distStart < 1.0) {
                    wallInits[other.id] = ov
                    joinedIsStart[other.id] = true
                } else if other.wallAtEnd == wall.id || (other.id == joinedId && distEnd < 1.0) {
                    wallInits[other.id] = ov
                    joinedIsStart[other.id] = false
                }
            }

            armedInitialWallOverrides = wallInits
            armedJoinedWallEndpointIsStart = joinedIsStart
        case .roomVertex(let id, _):
            if let room = scene.rooms.first(where: { $0.id == id }) {
                armedInitialRoomPoints = activeRoomOverrides[id] ?? room.points
            }
        }
    }

    func handleMouseDragged(
        screenPoint: CGPoint,
        shiftPressed: Bool,
        optionPressed: Bool,
        commandPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        lastDragScreenPoint = screenPoint
        lastShiftPressed = shiftPressed
        lastOptionPressed = optionPressed
        lastCommandPressed = commandPressed

        if let handle = armedHandle {
            updateHandleDrag(
                handle,
                screenPoint: screenPoint,
                shiftPressed: shiftPressed,
                commandPressed: commandPressed,
                viewport: viewport,
                scene: scene
            )
            return
        }

        updatePieceMoveDrag(
            screenPoint: screenPoint,
            optionPressed: optionPressed,
            commandPressed: commandPressed,
            viewport: viewport,
            scene: scene
        )
    }

    func handleModifierFlagsChanged(
        shiftPressed: Bool,
        optionPressed: Bool,
        commandPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        guard isDragging, let screenPoint = lastDragScreenPoint else { return }
        handleMouseDragged(
            screenPoint: screenPoint,
            shiftPressed: shiftPressed,
            optionPressed: optionPressed,
            commandPressed: commandPressed,
            viewport: viewport,
            scene: scene
        )
    }

    private func updateHandleDrag(
        _ handle: PlanHandleKind,
        screenPoint: CGPoint,
        shiftPressed: Bool,
        commandPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        if !isDragging {
            let screenDist = hypot(screenPoint.x - armedMouseDownScreen.x, screenPoint.y - armedMouseDownScreen.y)
            guard screenDist >= 2.0 else { return }
            isDragging = true
        }

        let worldPoint = viewport.worldPoint(for: screenPoint)
        let magnetismActive = AppPreferences.shared.magnetism != commandPressed
        let snapSettings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )

        switch handle {
        case .pieceRotate(let pieceId):
            guard let initial = armedInitialPieces[pieceId] else { return }
            let pointerAngle = atan2(worldPoint.y - initial.y, worldPoint.x - initial.x)
            let cornerLocalAngle = atan2(-initial.depth / 2.0, -initial.width / 2.0)
            let rawAngle = pointerAngle - cornerLocalAngle
            let wallAngles = scene.walls.map { atan2($0.end.y - $0.start.y, $0.end.x - $0.start.x) }
            let angle = magnetismActive
                ? PlanSnapping.snapAngle(rawAngle, wallAngles: wallAngles, settings: snapSettings)
                : rawAngle
            var next = initial
            next.angle = angle
            piecePreviewOverrides = [pieceId: next]
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Angle : \(Self.formatAngleDegrees(angle))"
            )

        case .pieceElevation(let pieceId):
            guard let initial = armedInitialPieces[pieceId] else { return }
            let deltaCm = (armedMouseDownScreen.y - screenPoint.y) / max(0.2, viewport.scale)
            let rawElev = max(0.0, initial.elevation + deltaCm)
            let elev = max(0.0, magnetismActive ? PlanSnapping.snapLength(rawElev, settings: snapSettings) : rawElev)
            var next = initial
            next.elevation = elev
            piecePreviewOverrides = [pieceId: next]
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Élévation : \(AppPreferences.shared.format(elev))"
            )

        case .pieceHeight(let pieceId):
            guard let initial = armedInitialPieces[pieceId] else { return }
            let deltaCm = (armedMouseDownScreen.y - screenPoint.y) / max(0.2, viewport.scale)
            let rawHeight = max(1.0, initial.height + deltaCm)
            let height = max(1.0, magnetismActive ? PlanSnapping.snapLength(rawHeight, settings: snapSettings) : rawHeight)
            var next = initial
            next.height = height
            piecePreviewOverrides = [pieceId: next]
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Hauteur : \(AppPreferences.shared.format(height))"
            )

        case .pieceResize(let pieceId):
            guard let initial = armedInitialPieces[pieceId],
                  let rawPiece = scene.pieces.first(where: { $0.id == pieceId }) else { return }
            let initialPiece = initial.applied(to: rawPiece)
            let topLeft = PlanGeometryMath.pieceCorners(initialPiece)[0]
            let dx = worldPoint.x - topLeft.x
            let dy = worldPoint.y - topLeft.y
            let c = cos(initial.angle)
            let s = sin(initial.angle)
            let rawW = max(2.0, dx * c + dy * s)
            let rawD = max(2.0, -dx * s + dy * c)
            var w = max(2.0, magnetismActive ? PlanSnapping.snapLength(rawW, settings: snapSettings) : rawW)
            var d = max(2.0, magnetismActive ? PlanSnapping.snapLength(rawD, settings: snapSettings) : rawD)

            if shiftPressed {
                let ratio = initial.width / max(0.1, initial.depth)
                let wRel = abs(w - initial.width) / max(1.0, initial.width)
                let dRel = abs(d - initial.depth) / max(1.0, initial.depth)
                if wRel >= dRel {
                    d = max(2.0, w / ratio)
                } else {
                    w = max(2.0, d * ratio)
                }
            }

            let cx = topLeft.x + (w / 2.0) * c - (d / 2.0) * s
            let cy = topLeft.y + (w / 2.0) * s + (d / 2.0) * c
            var next = initial
            next.x = cx
            next.y = cy
            next.width = w
            next.depth = d
            piecePreviewOverrides = [pieceId: next]
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "\(AppPreferences.shared.format(w)) × \(AppPreferences.shared.format(d))"
            )

        case .wallStart(let wallId), .wallEnd(let wallId):
            let isStart = if case .wallStart = handle { true } else { false }
            let excludedIds = Set(armedInitialWallOverrides.keys)
            let otherWalls = scene.wallInputs.filter { !excludedIds.contains($0.id) }
            let snappedPt = PlanSnapping.snapPoint(worldPoint, walls: otherWalls, settings: snapSettings)

            var updated: [String: WallEndpointOverride] = [:]
            for (id, ov) in armedInitialWallOverrides {
                var copy = ov
                if id == wallId {
                    if isStart { copy.start = snappedPt } else { copy.end = snappedPt }
                } else if let joinedStart = armedJoinedWallEndpointIsStart[id] {
                    if joinedStart { copy.start = snappedPt } else { copy.end = snappedPt }
                }
                updated[id] = copy
            }
            wallPreviewOverrides = updated
            if let primary = updated[wallId] {
                let len = hypot(primary.end.x - primary.start.x, primary.end.y - primary.start.y)
                let deg = atan2(-(primary.end.y - primary.start.y), primary.end.x - primary.start.x) * 180.0 / .pi
                valueBubble = PlanValueBubble(
                    screenPoint: screenPoint,
                    text: "\(AppPreferences.shared.format(len))  \(Self.formatAngleDegreesValue(deg))°"
                )
            }

        case .roomVertex(let roomId, let index):
            guard armedInitialRoomPoints.indices.contains(index) else { return }
            let snappedPt = PlanSnapping.snapPoint(worldPoint, walls: scene.wallInputs, settings: snapSettings)
            var pts = armedInitialRoomPoints
            pts[index] = snappedPt
            roomPreviewOverrides = [roomId: pts]
            let area = Polygon2D.area(pts)
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Aire : \(PlanFormatters.areaM2(area))"
            )
        }
    }

    private func updatePieceMoveDrag(
        screenPoint: CGPoint,
        optionPressed: Bool,
        commandPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        guard let primaryId = armedPrimaryId,
              let primaryStart = armedInitialPieces[primaryId],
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
        let proposedCenter = PlanPoint(x: primaryStart.x + rawDx, y: primaryStart.y + rawDy)

        let magnetismActive = AppPreferences.shared.magnetism != commandPressed
        let snapSettings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )

        let movingFootprint = PieceFootprint(
            id: primaryId,
            center: PlanPoint(x: primaryStart.x, y: primaryStart.y),
            width: primaryStart.width,
            depth: primaryStart.depth,
            angle: primaryStart.angle,
            isDoorOrWindow: primaryPiece.kind == .doorOrWindow
        )

        let otherPieces: [PieceFootprint] = scene.pieces.compactMap { piece in
            if !optionPressed && armedInitialPieces[piece.id] != nil {
                return nil
            }
            return PieceFootprint(
                id: piece.id,
                center: PlanPoint(x: piece.x, y: piece.y),
                width: piece.width,
                depth: piece.depth,
                angle: piece.angle,
                isDoorOrWindow: piece.kind == .doorOrWindow
            )
        }

        let snap = PlanSnapping.snapPiece(
            movingFootprint,
            proposedCenter: proposedCenter,
            walls: scene.wallInputs,
            others: otherPieces,
            settings: snapSettings
        )

        let dx = snap.center.x - primaryStart.x
        let dy = snap.center.y - primaryStart.y
        let isSingle = armedInitialPieces.count == 1

        isOptionDuplicateDrag = optionPressed
        duplicateDelta = PlanPoint(x: dx, y: dy)
        duplicateSnappedAngle = isSingle ? snap.angle : nil
        duplicateSnappedDepth = isSingle ? snap.depth : nil

        if optionPressed {
            piecePreviewOverrides = [:]
            var ghosts: [HomePiece] = []
            for (id, startOv) in armedInitialPieces {
                guard let base = scene.pieces.first(where: { $0.id == id }) else { continue }
                var ov = startOv
                ov.x += dx
                ov.y += dy
                if id == primaryId && isSingle {
                    ov.angle = snap.angle
                    if let snappedDepth = snap.depth {
                        ov.depth = snappedDepth
                    }
                }
                ghosts.append(ov.applied(to: base))
            }
            ghostPieces = ghosts
        } else {
            ghostPieces = []
            var overrides: [String: PieceOverride] = [:]
            for (id, startOv) in armedInitialPieces {
                var ov = startOv
                ov.x += dx
                ov.y += dy
                if id == primaryId && isSingle {
                    ov.angle = snap.angle
                    if let snappedDepth = snap.depth {
                        ov.depth = snappedDepth
                    }
                }
                overrides[id] = ov
            }
            piecePreviewOverrides = overrides
        }

        snapGuides = snap.guides

        var movedPrimary = primaryStart.applied(to: primaryPiece)
        movedPrimary.x = snap.center.x
        movedPrimary.y = snap.center.y
        if isSingle {
            movedPrimary.angle = snap.angle
            if let d = snap.depth { movedPrimary.depth = d }
        }
        dynamicDistances = PlanGeometryMath.wallDistances(for: movedPrimary, wallOutlines: scene.wallOutlines)
    }

    func handleMouseUp(scene: LevelSceneData, store: HomeStore) {
        if isDragging {
            if let handle = armedHandle {
                commitHandleDrag(handle, scene: scene, store: store)
            } else if isOptionDuplicateDrag, !armedInitialPieces.isEmpty {
                let ids = Array(armedInitialPieces.keys)
                let dx = duplicateDelta.x
                let dy = duplicateDelta.y
                let snappedAngle = duplicateSnappedAngle
                let snappedDepth = duplicateSnappedDepth
                let primaryOriginal = armedPrimaryId.flatMap { armedInitialPieces[$0] }

                ghostPieces = []
                snapGuides = []
                dynamicDistances = nil

                let label = ids.count == 1 ? "Dupliquer et déplacer meuble" : "Dupliquer et déplacer \(ids.count) meubles"
                Task {
                    do {
                        let newIdsBox = PlanResultBox<[String]>([])
                        let changed = try await store.session.apply(label) { doc in
                            let newIds = try doc.duplicateElements(ids, dx: dx, dy: dy)
                            if ids.count == 1, let newId = newIds.first, let orig = primaryOriginal {
                                if let angle = snappedAngle {
                                    try doc.movePiece(id: newId, x: orig.x + dx, y: orig.y + dy, angle: angle)
                                }
                                if let depth = snappedDepth {
                                    try doc.resizePiece(id: newId, width: orig.width, depth: depth, height: orig.height)
                                }
                            }
                            newIdsBox.set(newIds)
                        }
                        if changed {
                            await store.refresh()
                            store.selection = Set(newIdsBox.get())
                        }
                    } catch {
                        store.lastError = "\(label) : \(error)"
                    }
                }
            } else if !piecePreviewOverrides.isEmpty {
                let moved = piecePreviewOverrides
                let originals = armedInitialPieces
                let label = moveLabel(for: moved.keys, in: scene)
                committedRevision = store.revision
                pendingPieceOverrides = moved
                piecePreviewOverrides = [:]
                snapGuides = []
                dynamicDistances = nil

                store.apply(label) { doc in
                    for (id, ov) in moved {
                        let old = originals[id]
                        let angleChanged = old.map { abs($0.angle - ov.angle) > 1e-6 } ?? true
                        try doc.movePiece(id: id, x: ov.x, y: ov.y, angle: angleChanged ? ov.angle : nil)
                        if let old, abs(old.depth - ov.depth) > 1e-6 {
                            try doc.resizePiece(id: id, width: ov.width, depth: ov.depth, height: ov.height)
                        }
                    }
                }
            }
        } else if let singleId = pendingSingleSelectId {
            store.selection = [singleId]
        }

        ghostPieces = []
        snapGuides = []
        dynamicDistances = nil
        valueBubble = nil
        resetArmedState()
    }

    private func commitHandleDrag(_ handle: PlanHandleKind, scene: LevelSceneData, store: HomeStore) {
        switch handle {
        case .pieceRotate(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Pivoter \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            pendingPieceOverrides = [pieceId: ov]
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.movePiece(id: pieceId, x: ov.x, y: ov.y, angle: ov.angle)
            }

        case .pieceElevation(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Modifier élévation \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            pendingPieceOverrides = [pieceId: ov]
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.setPieceElevation(id: pieceId, elevation: ov.elevation)
            }

        case .pieceHeight(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Redimensionner \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            pendingPieceOverrides = [pieceId: ov]
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.resizePiece(id: pieceId, width: ov.width, depth: ov.depth, height: ov.height)
            }

        case .pieceResize(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Redimensionner \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            pendingPieceOverrides = [pieceId: ov]
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.movePiece(id: pieceId, x: ov.x, y: ov.y)
                try doc.resizePiece(id: pieceId, width: ov.width, depth: ov.depth, height: ov.height)
            }

        case .wallStart, .wallEnd:
            guard !wallPreviewOverrides.isEmpty else { return }
            let updates = wallPreviewOverrides
            committedRevision = store.revision
            pendingWallOverrides = updates
            wallPreviewOverrides = [:]
            store.apply("Modifier le mur") { doc in
                for (id, ov) in updates {
                    try doc.moveWall(id: id, start: ov.start, end: ov.end)
                }
            }

        case .roomVertex(let roomId, _):
            guard let pts = roomPreviewOverrides[roomId] else { return }
            committedRevision = store.revision
            pendingRoomOverrides = [roomId: pts]
            roomPreviewOverrides = [:]
            store.apply("Modifier la pièce") { doc in
                try doc.updateElement(id: roomId) { el in
                    el.children.removeAll { node in
                        if case .element(let child) = node {
                            return child.name == "point"
                        }
                        return false
                    }
                    let pointNodes: [XNode] = pts.map { pt in
                        .element(XElement(name: "point", attributes: [
                            XAttribute("x", sh3dNumber(pt.x)),
                            XAttribute("y", sh3dNumber(pt.y)),
                        ]))
                    }
                    el.children.insert(contentsOf: pointNodes, at: 0)
                }
            }
        }
    }

    // MARK: - Two-finger Rotation Gesture

    func handleRotateBegan(scene: LevelSceneData, store: HomeStore) {
        let selectedPieces = scene.pieces.filter { store.selection.contains($0.id) }
        guard !selectedPieces.isEmpty else { return }
        var initial: [String: PieceOverride] = [:]
        for p in selectedPieces {
            initial[p.id] = activePieceOverrides[p.id] ?? PieceOverride(from: p)
        }
        isTwoFingerRotating = true
        rotateInitialPieces = initial
        accumulatedRotateRadians = 0.0
    }

    func handleRotateChanged(
        deltaDegrees: Double,
        commandPressed: Bool,
        screenPoint: CGPoint,
        viewport: PlanViewport,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        if !isTwoFingerRotating {
            handleRotateBegan(scene: scene, store: store)
        }
        guard isTwoFingerRotating, !rotateInitialPieces.isEmpty else { return }

        accumulatedRotateRadians -= deltaDegrees * .pi / 180.0
        let magnetismActive = AppPreferences.shared.magnetism != commandPressed
        let snapSettings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )
        let wallAngles = scene.walls.map { atan2($0.end.y - $0.start.y, $0.end.x - $0.start.x) }

        var overrides: [String: PieceOverride] = [:]
        var firstAngle: Double?
        for (id, initial) in rotateInitialPieces {
            var ov = initial
            let rawAngle = initial.angle + accumulatedRotateRadians
            ov.angle = magnetismActive
                ? PlanSnapping.snapAngle(rawAngle, wallAngles: wallAngles, settings: snapSettings)
                : rawAngle
            overrides[id] = ov
            if firstAngle == nil { firstAngle = ov.angle }
        }
        piecePreviewOverrides = overrides
        if let firstAngle {
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Angle : \(Self.formatAngleDegrees(firstAngle))"
            )
        }
    }

    func handleRotateEnded(cancelled: Bool, scene: LevelSceneData, store: HomeStore) {
        guard isTwoFingerRotating else { return }
        isTwoFingerRotating = false
        valueBubble = nil

        if cancelled || piecePreviewOverrides.isEmpty {
            piecePreviewOverrides = [:]
            rotateInitialPieces = [:]
            accumulatedRotateRadians = 0.0
            return
        }

        let updates = piecePreviewOverrides
        let label = updates.count == 1
            ? "Pivoter \(pieceLabel(updates.keys.first ?? "", in: scene))"
            : "Pivoter \(updates.count) meubles"

        committedRevision = store.revision
        pendingPieceOverrides = updates
        piecePreviewOverrides = [:]
        rotateInitialPieces = [:]
        accumulatedRotateRadians = 0.0

        store.apply(label) { doc in
            for (id, ov) in updates {
                try doc.movePiece(id: id, x: ov.x, y: ov.y, angle: ov.angle)
            }
        }
    }

    // MARK: - Keyboard / Menu Editing

    @discardableResult
    func moveSelection(dx: Double, dy: Double, scene: LevelSceneData, store: HomeStore) -> Bool {
        let selectedPieces = scene.pieces.filter { store.selection.contains($0.id) }
        let selectedLabels = scene.labels.filter { store.selection.contains($0.id) }
        guard !selectedPieces.isEmpty || !selectedLabels.isEmpty else { return false }

        let pieceUpdates = selectedPieces.map { piece -> (id: String, x: Double, y: Double) in
            let ov = activePieceOverrides[piece.id]
            return (piece.id, (ov?.x ?? piece.x) + dx, (ov?.y ?? piece.y) + dy)
        }
        let labelUpdates = selectedLabels.map { label -> (id: String, x: Double, y: Double) in
            (label.id, label.x + dx, label.y + dy)
        }

        let label = !pieceUpdates.isEmpty
            ? moveLabel(for: pieceUpdates.map(\.id), in: scene)
            : "Déplacer texte"
        store.apply(label) { doc in
            for u in pieceUpdates {
                try doc.movePiece(id: u.id, x: u.x, y: u.y)
            }
            for u in labelUpdates {
                try doc.updateElement(id: u.id) { el in
                    el.setAttribute("x", sh3dNumber(u.x))
                    el.setAttribute("y", sh3dNumber(u.y))
                }
            }
        }
        return true
    }

    @discardableResult
    func rotateSelection90Degrees(scene: LevelSceneData, store: HomeStore) -> Bool {
        let selectedPieces = scene.pieces.filter { store.selection.contains($0.id) }
        guard !selectedPieces.isEmpty else { return false }

        let updates = selectedPieces.map { piece -> (id: String, x: Double, y: Double, angle: Double) in
            let ov = activePieceOverrides[piece.id]
            let x = ov?.x ?? piece.x
            let y = ov?.y ?? piece.y
            let currentAngle = ov?.angle ?? piece.angle
            let nextAngle = (currentAngle + .pi / 2.0).truncatingRemainder(dividingBy: 2.0 * .pi)
            return (piece.id, x, y, nextAngle)
        }

        let label = updates.count == 1
            ? "Pivoter \(pieceLabel(updates[0].id, in: scene))"
            : "Pivoter \(updates.count) meubles"

        store.apply(label) { doc in
            for u in updates {
                try doc.movePiece(id: u.id, x: u.x, y: u.y, angle: u.angle)
            }
        }
        return true
    }

    @discardableResult
    func copySelection(store: HomeStore) -> String? {
        let ids = Array(store.selection)
        guard !ids.isEmpty else { return nil }
        do {
            let xml = try store.document.home.copyFragment(ids)
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(xml, forType: Self.clipboardPasteboardType)
            pb.setString(xml, forType: .string)
            lastClipboardXML = xml
            pasteChainCount = 0
            return xml
        } catch {
            store.lastError = "Copier : \(error)"
            return nil
        }
    }

    func cutSelection(store: HomeStore) {
        guard copySelection(store: store) != nil else { return }
        let ids = Array(store.selection)
        store.selection = []
        store.apply("Couper") { doc in
            try doc.deleteElements(ids)
        }
    }

    func pasteFromPasteboard(store: HomeStore, scene: LevelSceneData, explicitXML: String? = nil) {
        let pb = NSPasteboard.general
        let rawXML = explicitXML
            ?? pb.string(forType: Self.clipboardPasteboardType)
            ?? pb.string(forType: .string)
        guard let xml = rawXML, xml.contains("<roomcraftClipboard") else { return }

        if xml == lastClipboardXML {
            pasteChainCount += 1
        } else {
            lastClipboardXML = xml
            pasteChainCount = 1
        }
        let offset = Double(pasteChainCount) * 20.0
        let levelId = scene.selectedLevelId

        Task {
            do {
                let idsBox = PlanResultBox<[String]>([])
                let changed = try await store.session.apply("Coller") { doc in
                    let ids = try doc.pasteFragment(xml, dx: offset, dy: offset, level: levelId)
                    idsBox.set(ids)
                }
                if changed {
                    await store.refresh()
                    store.selection = Set(idsBox.get())
                }
            } catch {
                store.lastError = "Coller : \(error)"
            }
        }
    }

    func canPasteFromPasteboard() -> Bool {
        let pb = NSPasteboard.general
        if pb.string(forType: Self.clipboardPasteboardType) != nil {
            return true
        }
        if let str = pb.string(forType: .string), str.contains("<roomcraftClipboard") {
            return true
        }
        return false
    }

    func duplicateSelection(store: HomeStore) {
        let ids = Array(store.selection)
        guard !ids.isEmpty else { return }
        Task {
            do {
                let idsBox = PlanResultBox<[String]>([])
                let changed = try await store.session.apply("Dupliquer") { doc in
                    let newIds = try doc.duplicateElements(ids, dx: 20.0, dy: 20.0)
                    idsBox.set(newIds)
                }
                if changed {
                    await store.refresh()
                    store.selection = Set(idsBox.get())
                }
            } catch {
                store.lastError = "Dupliquer : \(error)"
            }
        }
    }

    func deleteSelection(store: HomeStore) {
        let ids = Array(store.selection)
        guard !ids.isEmpty else { return }
        store.selection = []
        store.apply("Supprimer") { doc in
            try doc.deleteElements(ids)
        }
    }

    func selectAllInCurrentLevel(scene: LevelSceneData, store: HomeStore) {
        let allIds = scene.walls.map(\.id)
            + scene.rooms.map(\.id)
            + scene.pieces.map(\.id)
            + scene.labels.map(\.id)
            + scene.dimensionLines.map(\.id)
        store.selection = Set(allIds)
    }

    func editableElement(for id: String, in scene: LevelSceneData) -> PlanEditableElement? {
        if let piece = scene.pieces.first(where: { $0.id == id }) {
            return .piece(piece)
        }
        if let wall = scene.walls.first(where: { $0.id == id }) {
            return .wall(wall)
        }
        if let room = scene.rooms.first(where: { $0.id == id }) {
            return .room(room)
        }
        if let label = scene.labels.first(where: { $0.id == id }) {
            return .label(label)
        }
        return nil
    }

    // MARK: - Helpers

    private func pieceLabel(_ id: String, in scene: LevelSceneData) -> String {
        if let piece = scene.pieces.first(where: { $0.id == id }),
           let name = piece.name?.trimmingCharacters(in: .whitespacesAndNewlines),
           !name.isEmpty {
            return name
        }
        return "meuble"
    }

    private func moveLabel<S: Sequence>(for ids: S, in scene: LevelSceneData) -> String where S.Element == String {
        let idList = Array(ids)
        if idList.count == 1, let id = idList.first {
            return "Déplacer \(pieceLabel(id, in: scene))"
        }
        return "Déplacer \(idList.count) meubles"
    }

    private func resetArmedState() {
        armedPrimaryId = nil
        armedInitialPieces = [:]
        armedHandle = nil
        armedInitialWallOverrides = [:]
        armedJoinedWallEndpointIsStart = [:]
        armedInitialRoomPoints = []
        pendingSingleSelectId = nil
        isDragging = false
        isOptionDuplicateDrag = false
        duplicateSnappedAngle = nil
        duplicateSnappedDepth = nil
        lastDragScreenPoint = nil
    }

    private static func formatAngleDegrees(_ radians: Double) -> String {
        var deg = (radians * 180.0 / .pi).truncatingRemainder(dividingBy: 360.0)
        if deg < 0 { deg += 360.0 }
        return "\(formatAngleDegreesValue(deg))°"
    }

    private static func formatAngleDegreesValue(_ deg: Double) -> String {
        if abs(deg - deg.rounded()) < 0.05 {
            return "\(Int(deg.rounded()))"
        }
        return String(format: "%.1f", deg).replacingOccurrences(of: ".", with: ",")
    }
}
#endif
