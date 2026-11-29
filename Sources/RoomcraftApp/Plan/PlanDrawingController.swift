#if os(macOS)
import Combine
import Foundation
import CoreGraphics
import RoomcraftCore

@MainActor
final class PlanDrawingController: ObservableObject {
    @Published var wallChainPoints: [PlanPoint] = []
    @Published var wallCursorEnd: PlanPoint?
    @Published var wallSnappedToEndpoint: PlanPoint?
    @Published var wallPreviewLength: Double = 0.0
    @Published var wallPreviewAngleDeg: Double = 0.0

    @Published var roomPoints: [PlanPoint] = []
    @Published var roomCursorPoint: PlanPoint?

    @Published var dimensionStage: PlanOverlayPreview.DimensionPreviewStage = .idle
    @Published var dimensionStart: PlanPoint?
    @Published var dimensionEnd: PlanPoint?
    @Published var dimensionOffset: Double = 0.0

    @Published var snapGuides: [SnapGuide] = []
    @Published var valueBubble: PlanValueBubble?

    @Published var showWallSegmentPopover = false
    @Published var pendingLabelPlacement: PendingLabelPlacement?

    private var wallStartJoinedId: String?
    private var wallEndJoinedId: String?

    var hasActiveTrace: Bool {
        !wallChainPoints.isEmpty
            || !roomPoints.isEmpty
            || dimensionStage != .idle
            || pendingLabelPlacement != nil
            || showWallSegmentPopover
    }

    func overlayPreview(wallThickness: Double) -> PlanOverlayPreview {
        PlanOverlayPreview(
            wallChainPoints: wallChainPoints,
            wallCursorEnd: wallCursorEnd,
            wallThickness: wallThickness,
            wallSnappedToEndpoint: wallSnappedToEndpoint,
            roomPoints: roomPoints,
            roomCursorPoint: roomCursorPoint,
            dimensionStart: dimensionStart,
            dimensionEnd: dimensionEnd,
            dimensionOffset: dimensionOffset,
            dimensionStage: dimensionStage,
            snapGuides: snapGuides,
            valueBubble: valueBubble,
            ghostPieces: []
        )
    }

    func resetAll() {
        wallChainPoints = []
        wallCursorEnd = nil
        wallSnappedToEndpoint = nil
        wallPreviewLength = 0.0
        wallPreviewAngleDeg = 0.0
        wallStartJoinedId = nil
        wallEndJoinedId = nil

        roomPoints = []
        roomCursorPoint = nil

        dimensionStage = .idle
        dimensionStart = nil
        dimensionEnd = nil
        dimensionOffset = 0.0

        snapGuides = []
        valueBubble = nil
        showWallSegmentPopover = false
        pendingLabelPlacement = nil
    }

    /// Échap annule le tracé en cours (murs, pièces, cotes, texte) sans rien ajouter au document.
    /// La validation reste le double-clic, la fermeture de boucle ou Entrée.
    func handleEscape() {
        resetAll()
    }

    // MARK: - Mouse Moved

    func handleMouseMoved(
        screenPoint: CGPoint,
        commandPressed: Bool,
        mode: PlanToolMode,
        viewport: PlanViewport,
        scene: LevelSceneData
    ) {
        let worldPoint = viewport.worldPoint(for: screenPoint)
        let magnetismActive = AppPreferences.shared.magnetism != commandPressed
        let settings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )

        switch mode {
        case .wall:
            if let last = wallChainPoints.last {
                let snap = computeWallEndSnap(
                    start: last,
                    proposedEnd: worldPoint,
                    chainStart: wallChainPoints.count >= 3 ? wallChainPoints.first : nil,
                    walls: scene.wallInputs,
                    settings: settings
                )
                wallCursorEnd = snap.end
                wallPreviewLength = snap.length
                wallPreviewAngleDeg = snap.angleDegrees
                wallSnappedToEndpoint = snap.joinedWallId != nil ? snap.end : nil
                snapGuides = snap.guides
                valueBubble = PlanValueBubble(
                    screenPoint: screenPoint,
                    text: "\(AppPreferences.shared.format(snap.length))  \(Self.formatDeg(snap.angleDegrees))°"
                )
            } else {
                let snapped = PlanSnapping.snapPoint(worldPoint, walls: scene.wallInputs, settings: settings)
                wallSnappedToEndpoint = findEndpointMatch(near: snapped, in: scene.walls) != nil ? snapped : nil
                wallCursorEnd = nil
                snapGuides = []
                valueBubble = nil
            }

        case .room:
            let snapped = PlanSnapping.snapPoint(worldPoint, walls: scene.wallInputs, settings: settings)
            roomCursorPoint = snapped
            snapGuides = []
            if let last = roomPoints.last {
                let len = hypot(snapped.x - last.x, snapped.y - last.y)
                if roomPoints.count >= 2 {
                    let area = Polygon2D.area(roomPoints + [snapped])
                    valueBubble = PlanValueBubble(
                        screenPoint: screenPoint,
                        text: "\(AppPreferences.shared.format(len))  •  \(PlanFormatters.areaM2(area))"
                    )
                } else {
                    valueBubble = PlanValueBubble(
                        screenPoint: screenPoint,
                        text: AppPreferences.shared.format(len)
                    )
                }
            } else {
                valueBubble = nil
            }

        case .dimension:
            switch dimensionStage {
            case .idle:
                snapGuides = []
                valueBubble = nil
            case .pickingEnd:
                guard let start = dimensionStart else { return }
                let snap = PlanSnapping.snapWallEnd(start: start, proposedEnd: worldPoint, walls: scene.wallInputs, settings: settings)
                dimensionEnd = snap.end
                snapGuides = snap.guides
                valueBubble = PlanValueBubble(
                    screenPoint: screenPoint,
                    text: "\(AppPreferences.shared.format(snap.length))  \(Self.formatDeg(snap.angleDegrees))°"
                )
            case .pickingOffset:
                guard let start = dimensionStart, let end = dimensionEnd else { return }
                let dx = end.x - start.x
                let dy = end.y - start.y
                let len = hypot(dx, dy)
                guard len > 1e-6 else { return }
                let nx = -dy / len
                let ny = dx / len
                let rawOffset = (worldPoint.x - start.x) * nx + (worldPoint.y - start.y) * ny
                let offset = magnetismActive ? PlanSnapping.snapLength(rawOffset, settings: settings) : rawOffset
                dimensionOffset = offset
                snapGuides = []
                valueBubble = PlanValueBubble(
                    screenPoint: screenPoint,
                    text: "Décalage : \(AppPreferences.shared.format(abs(offset)))"
                )
            }

        case .select, .hand, .text:
            snapGuides = []
            valueBubble = nil
        }
    }

    // MARK: - Mouse Down

    func handleMouseDown(
        screenPoint: CGPoint,
        clickCount: Int,
        commandPressed: Bool,
        mode: PlanToolMode,
        viewport: PlanViewport,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        let worldPoint = viewport.worldPoint(for: screenPoint)
        let magnetismActive = AppPreferences.shared.magnetism != commandPressed
        let settings = SnapSettings(
            enabled: magnetismActive,
            pixelsPerCm: viewport.scale,
            thresholdPixels: 10.0,
            angleStepDegrees: 15.0
        )

        switch mode {
        case .wall:
            handleWallMouseDown(
                worldPoint: worldPoint,
                clickCount: clickCount,
                settings: settings,
                scene: scene,
                store: store
            )
        case .room:
            handleRoomMouseDown(
                worldPoint: worldPoint,
                clickCount: clickCount,
                settings: settings,
                scene: scene,
                store: store
            )
        case .dimension:
            handleDimensionMouseDown(
                screenPoint: screenPoint,
                worldPoint: worldPoint,
                settings: settings,
                scene: scene,
                store: store
            )
        case .text:
            pendingLabelPlacement = PendingLabelPlacement(worldPoint: worldPoint, screenPoint: screenPoint)
        case .select, .hand:
            break
        }
    }

    // MARK: - Wall Tool

    private func handleWallMouseDown(
        worldPoint: PlanPoint,
        clickCount: Int,
        settings: SnapSettings,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        if clickCount >= 2 {
            if wallChainPoints.count >= 2 {
                commitWallChain(scene: scene, store: store)
            }
            resetWallTrace()
            return
        }

        if wallChainPoints.isEmpty {
            let p0 = PlanSnapping.snapPoint(worldPoint, walls: scene.wallInputs, settings: settings)
            wallStartJoinedId = findEndpointMatch(near: p0, in: scene.walls)
            wallChainPoints = [p0]
            wallCursorEnd = p0
            wallEndJoinedId = nil
            return
        }

        guard let last = wallChainPoints.last else { return }
        let snap = computeWallEndSnap(
            start: last,
            proposedEnd: worldPoint,
            chainStart: wallChainPoints.count >= 3 ? wallChainPoints.first : nil,
            walls: scene.wallInputs,
            settings: settings
        )

        guard hypot(snap.end.x - last.x, snap.end.y - last.y) > 0.5 else { return }
        wallChainPoints.append(snap.end)
        wallEndJoinedId = snap.joinedWallId ?? findEndpointMatch(near: snap.end, in: scene.walls)
        wallCursorEnd = snap.end

        if wallChainPoints.count >= 4,
           let first = wallChainPoints.first,
           hypot(snap.end.x - first.x, snap.end.y - first.y) < 0.5 {
            commitWallChain(scene: scene, store: store)
            resetWallTrace()
        }
    }

    func commitWallSegmentFromInput(lengthCm: Double, angleDegrees: Double, scene: LevelSceneData, store: HomeStore) {
        showWallSegmentPopover = false
        guard let last = wallChainPoints.last, lengthCm > 0.5 else { return }
        let rad = angleDegrees * .pi / 180.0
        let nextEnd = PlanPoint(
            x: last.x + lengthCm * cos(rad),
            y: last.y - lengthCm * sin(rad)
        )
        wallChainPoints.append(nextEnd)
        wallEndJoinedId = findEndpointMatch(near: nextEnd, in: scene.walls)
        wallCursorEnd = nextEnd

        if wallChainPoints.count >= 4,
           let first = wallChainPoints.first,
           hypot(nextEnd.x - first.x, nextEnd.y - first.y) < 0.5 {
            commitWallChain(scene: scene, store: store)
            resetWallTrace()
        }
    }

    private func commitWallChain(scene: LevelSceneData, store: HomeStore) {
        let pts = wallChainPoints
        guard pts.count >= 2 else { return }

        let thickness = AppPreferences.shared.newWallThickness
        let height = AppPreferences.shared.newWallHeight
        let addBaseboards = AppPreferences.shared.newWallBaseboards
        let bbColor = PlanFormatters.argb(fromHex: AppPreferences.shared.baseboardColor) ?? 0xFFFFFFFF
        let bb = HomeBaseboard(
            thickness: AppPreferences.shared.baseboardThickness,
            height: AppPreferences.shared.baseboardHeight,
            color: bbColor
        )
        let levelId = scene.selectedLevelId

        let isClosed = pts.count >= 4 && hypot(pts.last!.x - pts.first!.x, pts.last!.y - pts.first!.y) < 0.5
        let startJoin = validatedJoinWallId(wallStartJoinedId, point: pts.first!, walls: scene.walls)
        let endJoin = isClosed ? nil : validatedJoinWallId(wallEndJoinedId, point: pts.last!, walls: scene.walls)

        let segmentCount = pts.count - 1
        let label = segmentCount == 1 ? "Ajouter un mur" : "Ajouter \(segmentCount) murs"

        store.apply(label) { doc in
            var createdIds: [String] = []
            for i in 0..<segmentCount {
                let s = pts[i]
                let e = pts[i + 1]
                let joinStart: String? = (i == 0) ? startJoin : createdIds[i - 1]
                let joinEnd: String?
                if i == segmentCount - 1 {
                    joinEnd = isClosed ? createdIds.first : endJoin
                } else {
                    joinEnd = nil
                }

                let newId = try doc.addWall(
                    NewWall(start: s, end: e, thickness: thickness, height: height, level: levelId),
                    joinStartTo: joinStart,
                    joinEndTo: joinEnd
                )
                if addBaseboards {
                    try doc.setBaseboard(wallId: newId, side: .left, bb)
                    try doc.setBaseboard(wallId: newId, side: .right, bb)
                }
                createdIds.append(newId)
            }
        }
    }

    private func resetWallTrace() {
        wallChainPoints = []
        wallCursorEnd = nil
        wallSnappedToEndpoint = nil
        wallPreviewLength = 0.0
        wallPreviewAngleDeg = 0.0
        wallStartJoinedId = nil
        wallEndJoinedId = nil
        snapGuides = []
        valueBubble = nil
        showWallSegmentPopover = false
    }

    // MARK: - Room Tool

    private func handleRoomMouseDown(
        worldPoint: PlanPoint,
        clickCount: Int,
        settings: SnapSettings,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        let levelId = scene.selectedLevelId

        if clickCount >= 2 {
            if roomPoints.count <= 1
                || (roomPoints.count == 2 && hypot(roomPoints[1].x - roomPoints[0].x, roomPoints[1].y - roomPoints[0].y) <= max(1.0, settings.thresholdCm)) {
                let wallInputs = scene.wallInputs
                if let detected = RoomDetection.roomPolygon(at: worldPoint, walls: wallInputs), detected.count >= 3 {
                    store.apply("Ajouter une pièce") { doc in
                        _ = try doc.addRoom(points: detected, name: nil, level: levelId)
                    }
                }
                resetRoomTrace()
                return
            }

            if roomPoints.count >= 3 {
                let pts = roomPoints
                store.apply("Ajouter une pièce") { doc in
                    _ = try doc.addRoom(points: pts, name: nil, level: levelId)
                }
            }
            resetRoomTrace()
            return
        }

        let snapped = PlanSnapping.snapPoint(worldPoint, walls: scene.wallInputs, settings: settings)
        if roomPoints.isEmpty {
            roomPoints = [snapped]
            roomCursorPoint = snapped
            return
        }

        if roomPoints.count >= 3,
           let first = roomPoints.first,
           hypot(snapped.x - first.x, snapped.y - first.y) <= max(0.5, settings.thresholdCm) {
            let pts = roomPoints
            store.apply("Ajouter une pièce") { doc in
                _ = try doc.addRoom(points: pts, name: nil, level: levelId)
            }
            resetRoomTrace()
            return
        }

        if let last = roomPoints.last, hypot(snapped.x - last.x, snapped.y - last.y) > 0.5 {
            roomPoints.append(snapped)
        }
    }

    private func resetRoomTrace() {
        roomPoints = []
        roomCursorPoint = nil
        valueBubble = nil
        snapGuides = []
    }

    // MARK: - Dimension Tool

    private func handleDimensionMouseDown(
        screenPoint: CGPoint,
        worldPoint: PlanPoint,
        settings: SnapSettings,
        scene: LevelSceneData,
        store: HomeStore
    ) {
        switch dimensionStage {
        case .idle:
            let start = PlanSnapping.snapPoint(worldPoint, walls: scene.wallInputs, settings: settings)
            dimensionStart = start
            dimensionEnd = start
            dimensionOffset = 0.0
            dimensionStage = .pickingEnd

        case .pickingEnd:
            guard let start = dimensionStart else { return }
            let snap = PlanSnapping.snapWallEnd(start: start, proposedEnd: worldPoint, walls: scene.wallInputs, settings: settings)
            guard hypot(snap.end.x - start.x, snap.end.y - start.y) > 0.5 else { return }
            dimensionEnd = snap.end
            dimensionOffset = 0.0
            dimensionStage = .pickingOffset
            snapGuides = []
            valueBubble = PlanValueBubble(
                screenPoint: screenPoint,
                text: "Décalage : \(AppPreferences.shared.format(0))"
            )

        case .pickingOffset:
            guard let start = dimensionStart, let end = dimensionEnd else { return }
            let offset = dimensionOffset
            let levelId = scene.selectedLevelId
            store.apply("Ajouter une cote") { doc in
                _ = try doc.addDimensionLine(start: start, end: end, offset: offset, level: levelId)
            }
            dimensionStage = .idle
            dimensionStart = nil
            dimensionEnd = nil
            dimensionOffset = 0.0
            snapGuides = []
            valueBubble = nil
        }
    }

    // MARK: - Text Tool

    func commitLabel(text: String, at worldPoint: PlanPoint, scene: LevelSceneData, store: HomeStore) {
        pendingLabelPlacement = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let levelId = scene.selectedLevelId
        store.apply("Ajouter un texte") { doc in
            _ = try doc.addLabel(text: trimmed, at: worldPoint, level: levelId)
        }
    }

    func cancelPendingLabel() {
        pendingLabelPlacement = nil
    }

    // MARK: - Helpers

    private struct ComputedWallEnd {
        var end: PlanPoint
        var joinedWallId: String?
        var length: Double
        var angleDegrees: Double
        var guides: [SnapGuide]
    }

    private func computeWallEndSnap(
        start: PlanPoint,
        proposedEnd: PlanPoint,
        chainStart: PlanPoint?,
        walls: [WallGeometryInput],
        settings: SnapSettings
    ) -> ComputedWallEnd {
        if settings.enabled, let chainStart,
           hypot(proposedEnd.x - chainStart.x, proposedEnd.y - chainStart.y) <= settings.thresholdCm {
            let dx = chainStart.x - start.x
            let dy = chainStart.y - start.y
            let len = hypot(dx, dy)
            let deg = atan2(-dy, dx) * 180.0 / .pi
            return ComputedWallEnd(end: chainStart, joinedWallId: nil, length: len, angleDegrees: deg, guides: [])
        }
        let snap = PlanSnapping.snapWallEnd(start: start, proposedEnd: proposedEnd, walls: walls, settings: settings)
        return ComputedWallEnd(
            end: snap.end,
            joinedWallId: snap.joinedWallId,
            length: snap.length,
            angleDegrees: snap.angleDegrees,
            guides: snap.guides
        )
    }

    private func findEndpointMatch(near point: PlanPoint, in walls: [HomeWall]) -> String? {
        for wall in walls {
            if hypot(wall.start.x - point.x, wall.start.y - point.y) <= 0.5
                || hypot(wall.end.x - point.x, wall.end.y - point.y) <= 0.5 {
                return wall.id
            }
        }
        return nil
    }

    private func validatedJoinWallId(_ candidateId: String?, point: PlanPoint, walls: [HomeWall]) -> String? {
        guard let candidateId, let wall = walls.first(where: { $0.id == candidateId }) else { return nil }
        if hypot(wall.start.x - point.x, wall.start.y - point.y) <= 0.5
            || hypot(wall.end.x - point.x, wall.end.y - point.y) <= 0.5 {
            return candidateId
        }
        return nil
    }

    private static func formatDeg(_ deg: Double) -> String {
        if abs(deg - deg.rounded()) < 0.05 {
            return "\(Int(deg.rounded()))"
        }
        return String(format: "%.1f", deg).replacingOccurrences(of: ".", with: ",")
    }
}
#endif
