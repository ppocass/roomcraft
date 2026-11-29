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

    @Published var labelPreviewOverrides: [String: PlanPoint] = [:]
    @Published var pendingLabelOverrides: [String: PlanPoint] = [:]

    @Published var dimensionPreviewOverrides: [String: PlanSegmentOverride] = [:]
    @Published var pendingDimensionOverrides: [String: PlanSegmentOverride] = [:]

    @Published var dynamicDistances: DynamicWallDistances?
    @Published var snapGuides: [SnapGuide] = []
    @Published var ghostPieces: [HomePiece] = []
    @Published var valueBubble: PlanValueBubble?
    @Published var marqueeWorldRect: CGRect?
    @Published var hoveredElementId: String?
    @Published var pasteboardRevision: Int = 0

    private var armedPrimaryId: String?
    private var armedMouseDownScreen: CGPoint = .zero
    private var armedAnchorWorld: PlanPoint = PlanPoint(x: 0, y: 0)
    private var armedInitialPieces: [String: PieceOverride] = [:]
    private var armedInitialGroupIds: Set<String> = []
    private var armedInitialWalls: [String: WallEndpointOverride] = [:]
    private var armedInitialRooms: [String: [PlanPoint]] = [:]
    private var armedInitialLabels: [String: PlanPoint] = [:]
    private var armedInitialDimensions: [String: PlanSegmentOverride] = [:]
    private var pendingSingleSelectId: String?
    private(set) var isDragging = false

    private var isMarqueeArmed = false
    private(set) var isMarqueeDragging = false
    private var marqueeStartWorld: PlanPoint = PlanPoint(x: 0, y: 0)
    private var marqueeBaseSelection: Set<String> = []

    private(set) var armedHandle: PlanHandleKind?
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
    private var rotateInitialGroupIds: Set<String> = []
    private var accumulatedRotateRadians: Double = 0.0

    private var committedRevision: Int?
    private var pendingRestoredGroupIds: Set<String> = []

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

    var activeLabelOverrides: [String: PlanPoint] {
        labelPreviewOverrides.isEmpty ? pendingLabelOverrides : labelPreviewOverrides
    }

    var activeDimensionOverrides: [String: PlanSegmentOverride] {
        dimensionPreviewOverrides.isEmpty ? pendingDimensionOverrides : dimensionPreviewOverrides
    }

    var isInteractionInProgress: Bool {
        armedPrimaryId != nil || armedHandle != nil || isTwoFingerRotating || isMarqueeArmed || isMarqueeDragging
    }

    var isElementDragging: Bool {
        isDragging && armedPrimaryId != nil
    }

    var needsAutoScrollTimer: Bool {
        (isDragging || isMarqueeDragging) && lastDragScreenPoint != nil
    }

    func handleRevisionChange(_ newRevision: Int, store: HomeStore) {
        if let committedRevision, newRevision != committedRevision {
            pendingPieceOverrides = [:]
            pendingWallOverrides = [:]
            pendingRoomOverrides = [:]
            pendingLabelOverrides = [:]
            pendingDimensionOverrides = [:]
            self.committedRevision = nil
        }
        if !pendingRestoredGroupIds.isEmpty {
            let toRestore = pendingRestoredGroupIds.filter { store.document.home.element(id: $0) != nil }
            pendingRestoredGroupIds = []
            if !toRestore.isEmpty {
                store.selection.formUnion(toRestore)
            }
        }
    }

    func clearPendingOverridesOnError() {
        pendingPieceOverrides = [:]
        pendingWallOverrides = [:]
        pendingRoomOverrides = [:]
        pendingLabelOverrides = [:]
        pendingDimensionOverrides = [:]
        pendingRestoredGroupIds = []
    }

    func cancelActiveGesture() {
        piecePreviewOverrides = [:]
        wallPreviewOverrides = [:]
        roomPreviewOverrides = [:]
        labelPreviewOverrides = [:]
        dimensionPreviewOverrides = [:]
        dynamicDistances = nil
        snapGuides = []
        ghostPieces = []
        valueBubble = nil
        marqueeWorldRect = nil
        isTwoFingerRotating = false
        rotateInitialPieces = [:]
        rotateInitialGroupIds = []
        accumulatedRotateRadians = 0.0
        resetArmedState()
    }

    func updateHover(
        screenPoint: CGPoint,
        viewport: PlanViewport,
        scene: LevelSceneData,
        selection: Set<String>
    ) {
        guard !isInteractionInProgress else {
            if hoveredElementId != nil { hoveredElementId = nil }
            return
        }
        if PlanGeometryMath.hitTestHandle(
            screenPoint: screenPoint,
            selection: selection,
            scene: scene,
            viewport: viewport,
            pieceOverrides: activePieceOverrides,
            wallOverrides: activeWallOverrides,
            roomOverrides: activeRoomOverrides
        ) != nil {
            if hoveredElementId != nil { hoveredElementId = nil }
            return
        }
        let worldPoint = viewport.worldPoint(for: screenPoint)
        let hit = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: scene,
            scale: viewport.scale,
            pieceOverrides: activePieceOverrides,
            wallOverrides: activeWallOverrides,
            roomOverrides: activeRoomOverrides,
            labelOverrides: activeLabelOverrides,
            dimensionOverrides: activeDimensionOverrides,
            selectedIds: selection
        )
        if hoveredElementId != hit {
            hoveredElementId = hit
        }
    }

    func clearHover() {
        if hoveredElementId != nil {
            hoveredElementId = nil
        }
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
        commandPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData,
        store: HomeStore
    ) -> MouseDownResult {
        let worldPoint = viewport.worldPoint(for: screenPoint)
        resetArmedState()
        hoveredElementId = nil

        let togglePressed = shiftPressed || commandPressed

        if clickCount >= 2 && !togglePressed {
            if let hitId = PlanGeometryMath.hitTest(
                worldPoint: worldPoint,
                scene: scene,
                scale: viewport.scale,
                pieceOverrides: activePieceOverrides,
                wallOverrides: activeWallOverrides,
                roomOverrides: activeRoomOverrides,
                labelOverrides: activeLabelOverrides,
                dimensionOverrides: activeDimensionOverrides,
                selectedIds: store.selection
            ) {
                store.selection = [hitId]
                if let editable = editableElement(for: hitId, in: scene) {
                    return .openEditSheet(editable)
                }
            }
            return .none
        }

        // 1. Handle hit-test takes priority when a single element is selected
        if !togglePressed,
           let handle = PlanGeometryMath.hitTestHandle(
               screenPoint: screenPoint,
               selection: store.selection,
               scene: scene,
               viewport: viewport,
               pieceOverrides: activePieceOverrides,
               wallOverrides: activeWallOverrides,
               roomOverrides: activeRoomOverrides
           ) {
            armHandleDrag(handle, screenPoint: screenPoint, worldPoint: worldPoint, scene: scene)
            return .none
        }

        // 2. Body hit-test
        let hitId = PlanGeometryMath.hitTest(
            worldPoint: worldPoint,
            scene: scene,
            scale: viewport.scale,
            pieceOverrides: activePieceOverrides,
            wallOverrides: activeWallOverrides,
            roomOverrides: activeRoomOverrides,
            labelOverrides: activeLabelOverrides,
            dimensionOverrides: activeDimensionOverrides,
            selectedIds: store.selection
        )

        if togglePressed {
            if let hitId {
                if store.selection.contains(hitId) {
                    store.selection.remove(hitId)
                } else {
                    store.selection.insert(hitId)
                }
                return .none
            }
            // Shift/Cmd + drag from empty space = additive marquee selection
            isMarqueeArmed = true
            armedMouseDownScreen = screenPoint
            marqueeStartWorld = worldPoint
            marqueeBaseSelection = store.selection
            return .none
        }

        guard let hitId else {
            store.selection = []
            isMarqueeArmed = true
            armedMouseDownScreen = screenPoint
            marqueeStartWorld = worldPoint
            marqueeBaseSelection = []
            return .none
        }

        if store.selection.contains(hitId) {
            pendingSingleSelectId = store.selection.count > 1 ? hitId : nil
        } else {
            store.selection = [hitId]
        }

        armSelectionMoveDrag(
            primaryId: hitId,
            screenPoint: screenPoint,
            worldPoint: worldPoint,
            scene: scene,
            selection: store.selection
        )

        return .none
    }

    private func armSelectionMoveDrag(
        primaryId: String,
        screenPoint: CGPoint,
        worldPoint: PlanPoint,
        scene: LevelSceneData,
        selection: Set<String>
    ) {
        var initialPieces: [String: PieceOverride] = [:]
        var initialGroupIds = Set<String>()
        for piece in scene.pieces where selection.contains(piece.id) {
            initialPieces[piece.id] = activePieceOverrides[piece.id] ?? PieceOverride(from: piece)
        }
        for group in scene.groups where selection.contains(group.id) {
            initialPieces[group.id] = activePieceOverrides[group.id] ?? PieceOverride(from: group)
            initialGroupIds.insert(group.id)
        }

        var initialWalls: [String: WallEndpointOverride] = [:]
        for wall in scene.walls where selection.contains(wall.id) {
            initialWalls[wall.id] = activeWallOverrides[wall.id] ?? WallEndpointOverride(start: wall.start, end: wall.end)
        }

        var initialRooms: [String: [PlanPoint]] = [:]
        for room in scene.rooms where selection.contains(room.id) {
            initialRooms[room.id] = activeRoomOverrides[room.id] ?? room.points
        }

        var initialLabels: [String: PlanPoint] = [:]
        for label in scene.labels where selection.contains(label.id) {
            initialLabels[label.id] = activeLabelOverrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
        }

        var initialDimensions: [String: PlanSegmentOverride] = [:]
        for dim in scene.dimensionLines where selection.contains(dim.id) {
            initialDimensions[dim.id] = activeDimensionOverrides[dim.id] ?? PlanSegmentOverride(start: dim.start, end: dim.end)
        }

        guard !initialPieces.isEmpty || !initialWalls.isEmpty || !initialRooms.isEmpty
                || !initialLabels.isEmpty || !initialDimensions.isEmpty else {
            return
        }

        armedPrimaryId = primaryId
        armedMouseDownScreen = screenPoint
        armedAnchorWorld = worldPoint
        armedInitialPieces = initialPieces
        armedInitialGroupIds = initialGroupIds
        armedInitialWalls = initialWalls
        armedInitialRooms = initialRooms
        armedInitialLabels = initialLabels
        armedInitialDimensions = initialDimensions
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
            } else if let group = scene.group(id: id) {
                armedInitialPieces = [id: activePieceOverrides[id] ?? PieceOverride(from: group)]
                armedInitialGroupIds = [id]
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
        scene: LevelSceneData,
        store: HomeStore
    ) {
        lastDragScreenPoint = screenPoint
        lastShiftPressed = shiftPressed
        lastOptionPressed = optionPressed
        lastCommandPressed = commandPressed

        if isMarqueeArmed {
            updateMarqueeDrag(screenPoint: screenPoint, viewport: viewport, scene: scene, store: store)
            return
        }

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

        updateSelectionMoveDrag(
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
        scene: LevelSceneData,
        store: HomeStore
    ) {
        guard (isDragging || isMarqueeDragging), let screenPoint = lastDragScreenPoint else { return }
        handleMouseDragged(
            screenPoint: screenPoint,
            shiftPressed: shiftPressed,
            optionPressed: optionPressed,
            commandPressed: commandPressed,
            viewport: viewport,
            scene: scene,
            store: store
        )
    }

    /// Auto-scrolls the viewport when dragging near the canvas edges and refreshes the live drag/marquee state.
    func performAutoScrollStep(
        viewport: inout PlanViewport,
        canvasSize: CGSize,
        scene: LevelSceneData,
        store: HomeStore
    ) -> Bool {
        guard (isDragging || isMarqueeDragging),
              let screenPoint = lastDragScreenPoint,
              canvasSize.width > 40,
              canvasSize.height > 40 else {
            return false
        }

        let edgeMargin: CGFloat = 28.0
        let maxSpeed: CGFloat = 14.0
        var panX: CGFloat = 0.0
        var panY: CGFloat = 0.0

        if screenPoint.x < edgeMargin {
            let ratio = min(1.5, max(0.0, (edgeMargin - screenPoint.x) / edgeMargin))
            panX = maxSpeed * ratio
        } else if screenPoint.x > canvasSize.width - edgeMargin {
            let ratio = min(1.5, max(0.0, (screenPoint.x - (canvasSize.width - edgeMargin)) / edgeMargin))
            panX = -maxSpeed * ratio
        }

        if screenPoint.y < edgeMargin {
            let ratio = min(1.5, max(0.0, (edgeMargin - screenPoint.y) / edgeMargin))
            panY = maxSpeed * ratio
        } else if screenPoint.y > canvasSize.height - edgeMargin {
            let ratio = min(1.5, max(0.0, (screenPoint.y - (canvasSize.height - edgeMargin)) / edgeMargin))
            panY = -maxSpeed * ratio
        }

        guard abs(panX) > 0.1 || abs(panY) > 0.1 else { return false }

        viewport.pan(by: CGSize(width: panX, height: panY))
        handleMouseDragged(
            screenPoint: screenPoint,
            shiftPressed: lastShiftPressed,
            optionPressed: lastOptionPressed,
            commandPressed: lastCommandPressed,
            viewport: viewport,
            scene: scene,
            store: store
        )
        return true
    }

    private func updateMarqueeDrag(
        screenPoint: CGPoint,
        viewport: PlanViewport,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        if !isMarqueeDragging {
            let screenDist = hypot(screenPoint.x - armedMouseDownScreen.x, screenPoint.y - armedMouseDownScreen.y)
            guard screenDist >= 3.0 else { return }
            isMarqueeDragging = true
        }

        let currentWorld = viewport.worldPoint(for: screenPoint)
        let minX = min(marqueeStartWorld.x, currentWorld.x)
        let maxX = max(marqueeStartWorld.x, currentWorld.x)
        let minY = min(marqueeStartWorld.y, currentWorld.y)
        let maxY = max(marqueeStartWorld.y, currentWorld.y)
        let worldRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        marqueeWorldRect = worldRect

        let touching = PlanGeometryMath.elementsIntersectingRect(
            worldRect,
            scene: scene,
            scale: viewport.scale,
            pieceOverrides: activePieceOverrides,
            wallOverrides: activeWallOverrides,
            roomOverrides: activeRoomOverrides,
            labelOverrides: activeLabelOverrides,
            dimensionOverrides: activeDimensionOverrides
        )
        store.selection = marqueeBaseSelection.union(touching)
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
            guard screenDist >= 3.0 else { return }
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

        func applyPieceOrGroupHandleOverride(id: String, initial: PieceOverride, next: PieceOverride) {
            var overrides: [String: PieceOverride] = [id: next]
            if let group = scene.group(id: id) {
                let childOverrides = PlanGeometryMath.transformGroupChildren(group, from: initial, to: next, scene: scene)
                for (childId, childOv) in childOverrides {
                    overrides[childId] = childOv
                }
            }
            piecePreviewOverrides = overrides
        }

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
            applyPieceOrGroupHandleOverride(id: pieceId, initial: initial, next: next)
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
            applyPieceOrGroupHandleOverride(id: pieceId, initial: initial, next: next)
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
            applyPieceOrGroupHandleOverride(id: pieceId, initial: initial, next: next)
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Hauteur : \(AppPreferences.shared.format(height))"
            )

        case .pieceResize(let pieceId):
            guard let initial = armedInitialPieces[pieceId] else { return }
            let corners = PlanGeometryMath.boxCorners(
                x: initial.x,
                y: initial.y,
                width: initial.width,
                depth: initial.depth,
                angle: initial.angle
            )
            let topLeft = corners[0]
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
            applyPieceOrGroupHandleOverride(id: pieceId, initial: initial, next: next)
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

    private func updateSelectionMoveDrag(
        screenPoint: CGPoint,
        optionPressed: Bool,
        commandPressed: Bool,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        guard let primaryId = armedPrimaryId else { return }

        if !isDragging {
            let screenDist = hypot(screenPoint.x - armedMouseDownScreen.x, screenPoint.y - armedMouseDownScreen.y)
            guard screenDist >= 3.0 else { return }
            isDragging = true
            pendingSingleSelectId = nil
        }

        let worldPoint = viewport.worldPoint(for: screenPoint)
        let rawDx = worldPoint.x - armedAnchorWorld.x
        let rawDy = worldPoint.y - armedAnchorWorld.y

        let magnetismActive = AppPreferences.shared.magnetism != commandPressed
        let snapSettings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )

        var dx = rawDx
        var dy = rawDy
        var snappedAngle: Double?
        var snappedDepth: Double?
        var computedGuides: [SnapGuide] = []
        var computedDistances: DynamicWallDistances?

        let hasOnlyPieces = armedInitialWalls.isEmpty && armedInitialRooms.isEmpty
            && armedInitialLabels.isEmpty && armedInitialDimensions.isEmpty
        let isSinglePieceOrGroup = hasOnlyPieces && armedInitialPieces.count == 1

        if let primaryStart = armedInitialPieces[primaryId] {
            let primaryPiece = scene.pieces.first(where: { $0.id == primaryId })
            let isDoorOrWindow = primaryPiece?.kind == .doorOrWindow
            let proposedCenter = PlanPoint(x: primaryStart.x + rawDx, y: primaryStart.y + rawDy)

            let movingFootprint = PieceFootprint(
                id: primaryId,
                center: PlanPoint(x: primaryStart.x, y: primaryStart.y),
                width: primaryStart.width,
                depth: primaryStart.depth,
                angle: primaryStart.angle,
                isDoorOrWindow: isDoorOrWindow
            )

            let excludedLeafIds = Set(armedInitialGroupIds.flatMap { scene.group(id: $0)?.leafPieceIds ?? [] })
            let otherPieces: [PieceFootprint] = scene.pieces.compactMap { piece in
                if !optionPressed && (armedInitialPieces[piece.id] != nil || excludedLeafIds.contains(piece.id)) {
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

            let excludedWallIds = optionPressed ? Set<String>() : Set(armedInitialWalls.keys)
            let snapWalls = scene.wallInputs.filter { !excludedWallIds.contains($0.id) }

            let snap = PlanSnapping.snapPiece(
                movingFootprint,
                proposedCenter: proposedCenter,
                walls: snapWalls,
                others: otherPieces,
                settings: snapSettings
            )

            dx = snap.center.x - primaryStart.x
            dy = snap.center.y - primaryStart.y
            if isSinglePieceOrGroup {
                snappedAngle = snap.angle
                if !armedInitialGroupIds.contains(primaryId) {
                    snappedDepth = snap.depth
                }
            }
            computedGuides = snap.guides

            if armedInitialWalls.isEmpty {
                let tempPiece = HomePiece(
                    id: primaryId,
                    kind: primaryPiece?.kind ?? .furniture,
                    level: primaryPiece?.level,
                    name: primaryPiece?.name,
                    x: snap.center.x,
                    y: snap.center.y,
                    elevation: primaryStart.elevation,
                    angle: isSinglePieceOrGroup ? snap.angle : primaryStart.angle,
                    width: primaryStart.width,
                    depth: snappedDepth ?? primaryStart.depth,
                    height: primaryStart.height,
                    model: primaryPiece?.model,
                    color: primaryPiece?.color,
                    visible: primaryPiece?.visible ?? true,
                    modelMirrored: primaryPiece?.modelMirrored ?? false,
                    groupPath: primaryPiece?.groupPath ?? []
                )
                computedDistances = PlanGeometryMath.wallDistances(for: tempPiece, wallOutlines: scene.wallOutlines)
            }
        } else if magnetismActive {
            dx = PlanSnapping.snapLength(rawDx, settings: snapSettings)
            dy = PlanSnapping.snapLength(rawDy, settings: snapSettings)
        }

        isOptionDuplicateDrag = optionPressed
        duplicateDelta = PlanPoint(x: dx, y: dy)
        duplicateSnappedAngle = snappedAngle
        duplicateSnappedDepth = snappedDepth

        if optionPressed {
            piecePreviewOverrides = [:]
            wallPreviewOverrides = [:]
            roomPreviewOverrides = [:]
            labelPreviewOverrides = [:]
            dimensionPreviewOverrides = [:]

            var ghosts: [HomePiece] = []
            for (id, startOv) in armedInitialPieces {
                var ov = startOv
                ov.x += dx
                ov.y += dy
                if id == primaryId && isSinglePieceOrGroup {
                    if let snappedAngle { ov.angle = snappedAngle }
                    if let snappedDepth { ov.depth = snappedDepth }
                }
                if let base = scene.pieces.first(where: { $0.id == id }) {
                    ghosts.append(ov.applied(to: base))
                } else if let group = scene.group(id: id) {
                    let childOvs = PlanGeometryMath.transformGroupChildren(group, from: startOv, to: ov, scene: scene)
                    for (leafId, leafOv) in childOvs {
                        if let base = scene.pieces.first(where: { $0.id == leafId }) {
                            ghosts.append(leafOv.applied(to: base))
                        }
                    }
                }
            }
            ghostPieces = ghosts
        } else {
            ghostPieces = []
            var pieceOvs: [String: PieceOverride] = [:]
            for (id, startOv) in armedInitialPieces {
                var ov = startOv
                ov.x += dx
                ov.y += dy
                if id == primaryId && isSinglePieceOrGroup {
                    if let snappedAngle { ov.angle = snappedAngle }
                    if let snappedDepth { ov.depth = snappedDepth }
                }
                pieceOvs[id] = ov
                if let group = scene.group(id: id) {
                    let childOvs = PlanGeometryMath.transformGroupChildren(group, from: startOv, to: ov, scene: scene)
                    for (leafId, leafOv) in childOvs {
                        pieceOvs[leafId] = leafOv
                    }
                }
            }
            piecePreviewOverrides = pieceOvs

            var wallOvs: [String: WallEndpointOverride] = [:]
            for (id, startWall) in armedInitialWalls {
                wallOvs[id] = WallEndpointOverride(
                    start: PlanPoint(x: startWall.start.x + dx, y: startWall.start.y + dy),
                    end: PlanPoint(x: startWall.end.x + dx, y: startWall.end.y + dy)
                )
            }
            wallPreviewOverrides = wallOvs

            var roomOvs: [String: [PlanPoint]] = [:]
            for (id, pts) in armedInitialRooms {
                roomOvs[id] = pts.map { PlanPoint(x: $0.x + dx, y: $0.y + dy) }
            }
            roomPreviewOverrides = roomOvs

            var labelOvs: [String: PlanPoint] = [:]
            for (id, pt) in armedInitialLabels {
                labelOvs[id] = PlanPoint(x: pt.x + dx, y: pt.y + dy)
            }
            labelPreviewOverrides = labelOvs

            var dimOvs: [String: PlanSegmentOverride] = [:]
            for (id, seg) in armedInitialDimensions {
                dimOvs[id] = PlanSegmentOverride(
                    start: PlanPoint(x: seg.start.x + dx, y: seg.start.y + dy),
                    end: PlanPoint(x: seg.end.x + dx, y: seg.end.y + dy)
                )
            }
            dimensionPreviewOverrides = dimOvs
        }

        snapGuides = computedGuides
        dynamicDistances = computedDistances

        if computedDistances == nil || !armedInitialWalls.isEmpty || !armedInitialRooms.isEmpty
            || !armedInitialLabels.isEmpty || !armedInitialDimensions.isEmpty || armedInitialPieces.count > 1 {
            let dist = hypot(dx, dy)
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Δ \(AppPreferences.shared.format(dist))  (\(AppPreferences.shared.format(dx)), \(AppPreferences.shared.format(dy)))"
            )
        } else {
            valueBubble = nil
        }
    }

    func handleMouseUp(scene: LevelSceneData, store: HomeStore) {
        if isMarqueeDragging {
            marqueeWorldRect = nil
            resetArmedState()
            return
        }
        if isMarqueeArmed {
            resetArmedState()
            return
        }

        if isDragging {
            if let handle = armedHandle {
                commitHandleDrag(handle, scene: scene, store: store)
            } else if isOptionDuplicateDrag {
                let ids = Array(armedInitialPieces.keys)
                    + Array(armedInitialWalls.keys)
                    + Array(armedInitialRooms.keys)
                    + Array(armedInitialLabels.keys)
                    + Array(armedInitialDimensions.keys)
                let dx = duplicateDelta.x
                let dy = duplicateDelta.y
                let snappedAngle = duplicateSnappedAngle
                let snappedDepth = duplicateSnappedDepth
                let primaryOriginal = armedPrimaryId.flatMap { armedInitialPieces[$0] }
                let singlePieceOnly = ids.count == 1 && armedInitialPieces.count == 1

                ghostPieces = []
                snapGuides = []
                dynamicDistances = nil

                if !ids.isEmpty {
                    let label = ids.count == 1 ? "Dupliquer et déplacer" : "Dupliquer et déplacer \(ids.count) éléments"
                    Task {
                        do {
                            let newIdsBox = PlanResultBox<[String]>([])
                            let changed = try await store.session.apply(label) { doc in
                                let newIds = try doc.duplicateElements(ids, dx: dx, dy: dy)
                                if singlePieceOnly, let newId = newIds.first, let orig = primaryOriginal {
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
                }
            } else {
                let topLevelPieceMoves = armedInitialPieces.keys.compactMap { id -> (id: String, ov: PieceOverride, old: PieceOverride)? in
                    guard let ov = piecePreviewOverrides[id], let old = armedInitialPieces[id] else { return nil }
                    return (id, ov, old)
                }
                let wallMoves = wallPreviewOverrides
                let roomMoves = roomPreviewOverrides
                let labelMoves = labelPreviewOverrides
                let dimMoves = dimensionPreviewOverrides

                let totalCount = topLevelPieceMoves.count + wallMoves.count + roomMoves.count + labelMoves.count + dimMoves.count
                if totalCount > 0 {
                    let label = selectionMoveLabel(
                        pieceIds: topLevelPieceMoves.map(\.id),
                        wallCount: wallMoves.count,
                        roomCount: roomMoves.count,
                        labelCount: labelMoves.count,
                        dimCount: dimMoves.count,
                        in: scene
                    )

                    committedRevision = store.revision
                    pendingRestoredGroupIds = armedInitialGroupIds
                    pendingPieceOverrides = piecePreviewOverrides
                    pendingWallOverrides = wallMoves
                    pendingRoomOverrides = roomMoves
                    pendingLabelOverrides = labelMoves
                    pendingDimensionOverrides = dimMoves

                    piecePreviewOverrides = [:]
                    wallPreviewOverrides = [:]
                    roomPreviewOverrides = [:]
                    labelPreviewOverrides = [:]
                    dimensionPreviewOverrides = [:]
                    snapGuides = []
                    dynamicDistances = nil

                    store.apply(label) { doc in
                        for item in topLevelPieceMoves {
                            let angleChanged = abs(item.old.angle - item.ov.angle) > 1e-6
                            try doc.movePiece(
                                id: item.id,
                                x: item.ov.x,
                                y: item.ov.y,
                                angle: angleChanged ? item.ov.angle : nil
                            )
                            if abs(item.old.depth - item.ov.depth) > 1e-6 {
                                try doc.resizePiece(
                                    id: item.id,
                                    width: item.ov.width,
                                    depth: item.ov.depth,
                                    height: item.ov.height
                                )
                            }
                        }
                        for (wallId, ov) in wallMoves {
                            try doc.moveWall(id: wallId, start: ov.start, end: ov.end)
                        }
                        for (roomId, pts) in roomMoves {
                            try Self.writeRoomPoints(id: roomId, points: pts, in: &doc)
                        }
                        for (labelId, pt) in labelMoves {
                            try doc.updateElement(id: labelId) { el in
                                el.setAttribute("x", sh3dNumber(pt.x))
                                el.setAttribute("y", sh3dNumber(pt.y))
                            }
                        }
                        for (dimId, seg) in dimMoves {
                            try doc.updateElement(id: dimId) { el in
                                el.setAttribute("xStart", sh3dNumber(seg.start.x))
                                el.setAttribute("yStart", sh3dNumber(seg.start.y))
                                el.setAttribute("xEnd", sh3dNumber(seg.end.x))
                                el.setAttribute("yEnd", sh3dNumber(seg.end.y))
                            }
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
        marqueeWorldRect = nil
        resetArmedState()
    }

    private func commitHandleDrag(_ handle: PlanHandleKind, scene: LevelSceneData, store: HomeStore) {
        switch handle {
        case .pieceRotate(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Pivoter \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            if scene.group(id: pieceId) != nil { pendingRestoredGroupIds = [pieceId] }
            pendingPieceOverrides = piecePreviewOverrides
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.movePiece(id: pieceId, x: ov.x, y: ov.y, angle: ov.angle)
            }

        case .pieceElevation(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Modifier élévation \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            if scene.group(id: pieceId) != nil { pendingRestoredGroupIds = [pieceId] }
            pendingPieceOverrides = piecePreviewOverrides
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.setPieceElevation(id: pieceId, elevation: ov.elevation)
            }

        case .pieceHeight(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Redimensionner \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            if scene.group(id: pieceId) != nil { pendingRestoredGroupIds = [pieceId] }
            pendingPieceOverrides = piecePreviewOverrides
            piecePreviewOverrides = [:]
            store.apply(label) { doc in
                try doc.resizePiece(id: pieceId, width: ov.width, depth: ov.depth, height: ov.height)
            }

        case .pieceResize(let pieceId):
            guard let ov = piecePreviewOverrides[pieceId] else { return }
            let label = "Redimensionner \(pieceLabel(pieceId, in: scene))"
            committedRevision = store.revision
            if scene.group(id: pieceId) != nil { pendingRestoredGroupIds = [pieceId] }
            pendingPieceOverrides = piecePreviewOverrides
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
                try Self.writeRoomPoints(id: roomId, points: pts, in: &doc)
            }
        }
    }

    private nonisolated static func writeRoomPoints(id: String, points: [PlanPoint], in doc: inout XDocument) throws {
        try doc.updateElement(id: id) { el in
            el.children.removeAll { node in
                if case .element(let child) = node {
                    return child.name == "point"
                }
                return false
            }
            let pointNodes: [XNode] = points.map { pt in
                .element(XElement(name: "point", attributes: [
                    XAttribute("x", sh3dNumber(pt.x)),
                    XAttribute("y", sh3dNumber(pt.y)),
                ]))
            }
            el.children.insert(contentsOf: pointNodes, at: 0)
        }
    }

    // MARK: - Two-finger Rotation Gesture

    func handleRotateBegan(scene: LevelSceneData, store: HomeStore) {
        var initial: [String: PieceOverride] = [:]
        var groupIds = Set<String>()
        for p in scene.pieces where store.selection.contains(p.id) {
            initial[p.id] = activePieceOverrides[p.id] ?? PieceOverride(from: p)
        }
        for g in scene.groups where store.selection.contains(g.id) {
            initial[g.id] = activePieceOverrides[g.id] ?? PieceOverride(from: g)
            groupIds.insert(g.id)
        }
        guard !initial.isEmpty else { return }
        isTwoFingerRotating = true
        rotateInitialPieces = initial
        rotateInitialGroupIds = groupIds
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
            if let group = scene.group(id: id) {
                let childOvs = PlanGeometryMath.transformGroupChildren(group, from: initial, to: ov, scene: scene)
                for (leafId, leafOv) in childOvs {
                    overrides[leafId] = leafOv
                }
            }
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
            rotateInitialGroupIds = []
            accumulatedRotateRadians = 0.0
            return
        }

        let topUpdates = rotateInitialPieces.keys.compactMap { id -> (id: String, ov: PieceOverride)? in
            guard let ov = piecePreviewOverrides[id] else { return nil }
            return (id, ov)
        }
        let label = topUpdates.count == 1
            ? "Pivoter \(pieceLabel(topUpdates[0].id, in: scene))"
            : "Pivoter \(topUpdates.count) meubles"

        committedRevision = store.revision
        pendingRestoredGroupIds = rotateInitialGroupIds
        pendingPieceOverrides = piecePreviewOverrides
        piecePreviewOverrides = [:]
        rotateInitialPieces = [:]
        rotateInitialGroupIds = []
        accumulatedRotateRadians = 0.0

        store.apply(label) { doc in
            for u in topUpdates {
                try doc.movePiece(id: u.id, x: u.ov.x, y: u.ov.y, angle: u.ov.angle)
            }
        }
    }

    // MARK: - Keyboard / Menu Editing

    @discardableResult
    func moveSelection(dx: Double, dy: Double, scene: LevelSceneData, store: HomeStore) -> Bool {
        let selectedPieces = scene.pieces.filter { store.selection.contains($0.id) }
        let selectedGroups = scene.groups.filter { store.selection.contains($0.id) }
        let selectedWalls = scene.walls.filter { store.selection.contains($0.id) }
        let selectedRooms = scene.rooms.filter { store.selection.contains($0.id) }
        let selectedLabels = scene.labels.filter { store.selection.contains($0.id) }
        let selectedDims = scene.dimensionLines.filter { store.selection.contains($0.id) }

        guard !selectedPieces.isEmpty || !selectedGroups.isEmpty || !selectedWalls.isEmpty
                || !selectedRooms.isEmpty || !selectedLabels.isEmpty || !selectedDims.isEmpty else {
            return false
        }

        var pieceUpdates: [(id: String, x: Double, y: Double)] = selectedPieces.map { piece in
            let ov = activePieceOverrides[piece.id]
            return (piece.id, (ov?.x ?? piece.x) + dx, (ov?.y ?? piece.y) + dy)
        }
        for group in selectedGroups {
            let ov = activePieceOverrides[group.id]
            pieceUpdates.append((group.id, (ov?.x ?? group.x) + dx, (ov?.y ?? group.y) + dy))
        }
        let wallUpdates = selectedWalls.map { wall -> (id: String, start: PlanPoint, end: PlanPoint) in
            let ov = activeWallOverrides[wall.id]
            let s = ov?.start ?? wall.start
            let e = ov?.end ?? wall.end
            return (wall.id, PlanPoint(x: s.x + dx, y: s.y + dy), PlanPoint(x: e.x + dx, y: e.y + dy))
        }
        let roomUpdates = selectedRooms.map { room -> (id: String, points: [PlanPoint]) in
            let pts = activeRoomOverrides[room.id] ?? room.points
            return (room.id, pts.map { PlanPoint(x: $0.x + dx, y: $0.y + dy) })
        }
        let labelUpdates = selectedLabels.map { label -> (id: String, x: Double, y: Double) in
            let pt = activeLabelOverrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
            return (label.id, pt.x + dx, pt.y + dy)
        }
        let dimUpdates = selectedDims.map { dim -> (id: String, start: PlanPoint, end: PlanPoint) in
            let seg = activeDimensionOverrides[dim.id] ?? PlanSegmentOverride(start: dim.start, end: dim.end)
            return (dim.id, PlanPoint(x: seg.start.x + dx, y: seg.start.y + dy), PlanPoint(x: seg.end.x + dx, y: seg.end.y + dy))
        }

        let label = selectionMoveLabel(
            pieceIds: pieceUpdates.map(\.id),
            wallCount: wallUpdates.count,
            roomCount: roomUpdates.count,
            labelCount: labelUpdates.count,
            dimCount: dimUpdates.count,
            in: scene
        )
        pendingRestoredGroupIds = Set(selectedGroups.map(\.id))

        store.apply(label) { doc in
            for u in pieceUpdates {
                try doc.movePiece(id: u.id, x: u.x, y: u.y)
            }
            for u in wallUpdates {
                try doc.moveWall(id: u.id, start: u.start, end: u.end)
            }
            for u in roomUpdates {
                try Self.writeRoomPoints(id: u.id, points: u.points, in: &doc)
            }
            for u in labelUpdates {
                try doc.updateElement(id: u.id) { el in
                    el.setAttribute("x", sh3dNumber(u.x))
                    el.setAttribute("y", sh3dNumber(u.y))
                }
            }
            for u in dimUpdates {
                try doc.updateElement(id: u.id) { el in
                    el.setAttribute("xStart", sh3dNumber(u.start.x))
                    el.setAttribute("yStart", sh3dNumber(u.start.y))
                    el.setAttribute("xEnd", sh3dNumber(u.end.x))
                    el.setAttribute("yEnd", sh3dNumber(u.end.y))
                }
            }
        }
        return true
    }

    @discardableResult
    func rotateSelection90Degrees(scene: LevelSceneData, store: HomeStore) -> Bool {
        var updates: [(id: String, x: Double, y: Double, angle: Double)] = []
        var groupIds = Set<String>()

        for piece in scene.pieces where store.selection.contains(piece.id) {
            let ov = activePieceOverrides[piece.id]
            let x = ov?.x ?? piece.x
            let y = ov?.y ?? piece.y
            let currentAngle = ov?.angle ?? piece.angle
            let nextAngle = (currentAngle + .pi / 2.0).truncatingRemainder(dividingBy: 2.0 * .pi)
            updates.append((piece.id, x, y, nextAngle))
        }
        for group in scene.groups where store.selection.contains(group.id) {
            let ov = activePieceOverrides[group.id]
            let x = ov?.x ?? group.x
            let y = ov?.y ?? group.y
            let currentAngle = ov?.angle ?? group.angle
            let nextAngle = (currentAngle + .pi / 2.0).truncatingRemainder(dividingBy: 2.0 * .pi)
            updates.append((group.id, x, y, nextAngle))
            groupIds.insert(group.id)
        }
        guard !updates.isEmpty else { return false }

        let label = updates.count == 1
            ? "Pivoter \(pieceLabel(updates[0].id, in: scene))"
            : "Pivoter \(updates.count) meubles"

        pendingRestoredGroupIds = groupIds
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
            pasteboardRevision &+= 1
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

    func canGroupSelection(selection: Set<String>, scene: LevelSceneData) -> Bool {
        guard selection.count >= 2 else { return false }
        var levels = Set<String?>()
        for id in selection {
            if let piece = scene.pieces.first(where: { $0.id == id }) {
                guard piece.groupPath.isEmpty else { return false }
                levels.insert(piece.level)
            } else if scene.topLevelGroupIds.contains(id), let group = scene.group(id: id) {
                levels.insert(group.level)
            } else {
                return false
            }
        }
        return levels.count <= 1
    }

    func canUngroupSelection(selection: Set<String>, scene: LevelSceneData) -> Bool {
        guard selection.count == 1, let id = selection.first else { return false }
        return scene.group(id: id) != nil
    }

    func groupSelection(scene: LevelSceneData, store: HomeStore) {
        guard canGroupSelection(selection: store.selection, scene: scene) else { return }
        let selected = store.selection
        // Preserve XML top-level document order
        var orderedIds: [String] = []
        for child in store.document.home.root.childElements {
            if let id = child.attribute("id"), selected.contains(id) {
                orderedIds.append(id)
            }
        }
        if orderedIds.count != selected.count {
            orderedIds = Array(selected)
        }
        guard orderedIds.count >= 2 else { return }

        Task {
            do {
                let groupIdBox = PlanResultBox<String?>(nil)
                let changed = try await store.session.apply("Grouper") { doc in
                    let groupId = try doc.groupPieces(orderedIds, name: "Groupe")
                    groupIdBox.set(groupId)
                }
                if changed {
                    await store.refresh()
                    if let groupId = groupIdBox.get() {
                        store.selection = [groupId]
                    }
                }
            } catch {
                store.lastError = "Grouper : \(error)"
            }
        }
    }

    func ungroupSelection(scene: LevelSceneData, store: HomeStore) {
        guard canUngroupSelection(selection: store.selection, scene: scene),
              let groupId = store.selection.first else { return }

        Task {
            do {
                let childIdsBox = PlanResultBox<[String]>([])
                let changed = try await store.session.apply("Dissocier") { doc in
                    let childIds = try doc.ungroupPieces(groupId)
                    childIdsBox.set(childIds)
                }
                if changed {
                    await store.refresh()
                    store.selection = Set(childIdsBox.get())
                }
            } catch {
                store.lastError = "Dissocier : \(error)"
            }
        }
    }

    func selectAllInCurrentLevel(scene: LevelSceneData, store: HomeStore) {
        let topLevelPieces = scene.pieces.filter { $0.groupPath.isEmpty }.map(\.id)
        let allIds = scene.walls.map(\.id)
            + scene.rooms.map(\.id)
            + topLevelPieces
            + Array(scene.topLevelGroupIds)
            + scene.labels.map(\.id)
            + scene.dimensionLines.map(\.id)
        store.selection = Set(allIds)
    }

    func editableElement(for id: String, in scene: LevelSceneData) -> PlanEditableElement? {
        if let piece = scene.pieces.first(where: { $0.id == id }) {
            return .piece(piece)
        }
        if let group = scene.group(id: id) {
            return .group(group)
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
        if let group = scene.group(id: id) {
            let name = group.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return name.isEmpty ? "groupe" : name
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

    private func selectionMoveLabel(
        pieceIds: [String],
        wallCount: Int,
        roomCount: Int,
        labelCount: Int,
        dimCount: Int,
        in scene: LevelSceneData
    ) -> String {
        let total = pieceIds.count + wallCount + roomCount + labelCount + dimCount
        if total == 1 {
            if let id = pieceIds.first { return "Déplacer \(pieceLabel(id, in: scene))" }
            if wallCount == 1 { return "Déplacer le mur" }
            if roomCount == 1 { return "Déplacer la pièce" }
            if labelCount == 1 { return "Déplacer texte" }
            if dimCount == 1 { return "Déplacer cote" }
        }
        if wallCount == 0 && roomCount == 0 && labelCount == 0 && dimCount == 0 && !pieceIds.isEmpty {
            return moveLabel(for: pieceIds, in: scene)
        }
        return "Déplacer \(total) éléments"
    }

    private func resetArmedState() {
        armedPrimaryId = nil
        armedInitialPieces = [:]
        armedInitialGroupIds = []
        armedInitialWalls = [:]
        armedInitialRooms = [:]
        armedInitialLabels = [:]
        armedInitialDimensions = [:]
        armedHandle = nil
        armedInitialWallOverrides = [:]
        armedJoinedWallEndpointIsStart = [:]
        armedInitialRoomPoints = []
        pendingSingleSelectId = nil
        isDragging = false
        isMarqueeArmed = false
        isMarqueeDragging = false
        marqueeBaseSelection = []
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
