#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

/// Viewport mapping between SH3D plan coordinates (cm, y down) and view points (px, y down).
struct PlanViewport: Equatable, Sendable {
    static let minScale: Double = 0.05
    static let maxScale: Double = 20.0

    var offset: CGPoint = .zero
    var scale: Double = 1.0

    func screenPoint(for world: PlanPoint) -> CGPoint {
        CGPoint(
            x: world.x * scale + offset.x,
            y: world.y * scale + offset.y
        )
    }

    func worldPoint(for screen: CGPoint) -> PlanPoint {
        PlanPoint(
            x: (screen.x - offset.x) / scale,
            y: (screen.y - offset.y) / scale
        )
    }

    mutating func zoom(by factor: Double, around screenAnchor: CGPoint) {
        let clamped = min(Self.maxScale, max(Self.minScale, scale * factor))
        guard clamped != scale else { return }
        let worldAnchor = worldPoint(for: screenAnchor)
        scale = clamped
        offset = CGPoint(
            x: screenAnchor.x - worldAnchor.x * clamped,
            y: screenAnchor.y - worldAnchor.y * clamped
        )
    }

    mutating func zoomTo(scale targetScale: Double, around screenAnchor: CGPoint) {
        let clamped = min(Self.maxScale, max(Self.minScale, targetScale))
        let worldAnchor = worldPoint(for: screenAnchor)
        scale = clamped
        offset = CGPoint(
            x: screenAnchor.x - worldAnchor.x * clamped,
            y: screenAnchor.y - worldAnchor.y * clamped
        )
    }

    mutating func pan(by delta: CGSize) {
        offset.x += delta.width
        offset.y += delta.height
    }

    static func fitted(bounds: PlanBounds?, in size: CGSize, margin: Double = 40.0) -> PlanViewport {
        guard size.width > 0, size.height > 0 else { return PlanViewport() }
        guard let bounds else {
            return PlanViewport(
                offset: CGPoint(x: size.width / 2, y: size.height / 2),
                scale: 1.0
            )
        }
        let availW = max(1.0, size.width - margin * 2.0)
        let availH = max(1.0, size.height - margin * 2.0)
        let worldW = max(1.0, bounds.width)
        let worldH = max(1.0, bounds.height)
        let scale = min(Self.maxScale, max(Self.minScale, min(availW / worldW, availH / worldH)))
        let center = bounds.center
        return PlanViewport(
            offset: CGPoint(
                x: size.width / 2.0 - center.x * scale,
                y: size.height / 2.0 - center.y * scale
            ),
            scale: scale
        )
    }
}

struct PlanBounds: Equatable, Sendable {
    var minX: Double
    var minY: Double
    var maxX: Double
    var maxY: Double

    var width: Double { maxX - minX }
    var height: Double { maxY - minY }
    var center: PlanPoint { PlanPoint(x: (minX + maxX) / 2.0, y: (minY + maxY) / 2.0) }

    mutating func expand(to point: PlanPoint) {
        if point.x < minX { minX = point.x }
        if point.y < minY { minY = point.y }
        if point.x > maxX { maxX = point.x }
        if point.y > maxY { maxY = point.y }
    }

    static func compute(
        rooms: [HomeRoom],
        walls: [HomeWall],
        wallOutlines: [String: [PlanPoint]],
        pieces: [HomePiece],
        labels: [HomeLabel],
        dimensionLines: [HomeDimensionLine]
    ) -> PlanBounds? {
        var bounds: PlanBounds?
        func include(_ p: PlanPoint) {
            if bounds == nil {
                bounds = PlanBounds(minX: p.x, minY: p.y, maxX: p.x, maxY: p.y)
            } else {
                bounds?.expand(to: p)
            }
        }

        for room in rooms {
            for p in room.points { include(p) }
        }
        for wall in walls {
            if let outline = wallOutlines[wall.id], !outline.isEmpty {
                for p in outline { include(p) }
            } else {
                include(wall.start)
                include(wall.end)
            }
        }
        for piece in pieces {
            for corner in PlanGeometryMath.pieceCorners(piece) {
                include(corner)
            }
        }
        for label in labels {
            include(PlanPoint(x: label.x, y: label.y))
        }
        for dim in dimensionLines {
            include(dim.start)
            include(dim.end)
        }
        return bounds
    }
}

/// Active elements filtered by the selected level, plus precomputed wall outlines.
struct LevelSceneData: Sendable {
    var levels: [HomeLevel]
    var selectedLevelId: String?
    var rooms: [HomeRoom]
    var walls: [HomeWall]
    var wallOutlines: [String: [PlanPoint]]
    var pieces: [HomePiece]
    var groups: [PlanGroup]
    var topLevelGroupIds: Set<String>
    var labels: [HomeLabel]
    var dimensionLines: [HomeDimensionLine]
    /// Archive entry of the icon drawn on the plan for each piece id (planIcon, else catalog icon), like SH3D.
    var pieceIconPaths: [String: String] = [:]

    func group(id: String) -> PlanGroup? {
        groups.first { $0.id == id }
    }

    var wallInputs: [WallGeometryInput] {
        walls.map {
            WallGeometryInput(
                id: $0.id,
                start: $0.start,
                end: $0.end,
                thickness: $0.thickness,
                arcExtent: $0.arcExtent,
                wallAtStart: $0.wallAtStart,
                wallAtEnd: $0.wallAtEnd
            )
        }
    }

    func effectiveWallOutlines(overrides: [String: WallEndpointOverride]) -> [String: [PlanPoint]] {
        guard !overrides.isEmpty else { return wallOutlines }
        let inputs = walls.map { wall -> WallGeometryInput in
            let ov = overrides[wall.id]
            return WallGeometryInput(
                id: wall.id,
                start: ov?.start ?? wall.start,
                end: ov?.end ?? wall.end,
                thickness: wall.thickness,
                arcExtent: wall.arcExtent,
                wallAtStart: wall.wallAtStart,
                wallAtEnd: wall.wallAtEnd
            )
        }
        return WallGeometry.outlines(inputs)
    }

    static func build(from snapshot: HomeSnapshot, homeXML: XDocument? = nil, selectedLevelId: String?) -> LevelSceneData {
        let sortedLevels = snapshot.levels.sorted {
            if $0.elevationIndex != $1.elevationIndex {
                return $0.elevationIndex < $1.elevationIndex
            }
            return $0.elevation < $1.elevation
        }

        let effectiveLevelId: String?
        if sortedLevels.isEmpty {
            effectiveLevelId = nil
        } else if let selectedLevelId, sortedLevels.contains(where: { $0.id == selectedLevelId }) {
            effectiveLevelId = selectedLevelId
        } else {
            effectiveLevelId = sortedLevels.first?.id
        }

        func isVisible(level: String?) -> Bool {
            guard let effectiveLevelId else { return true }
            return level == nil || level == effectiveLevelId
        }

        let rooms = snapshot.rooms.filter { isVisible(level: $0.level) }
        let walls = snapshot.walls.filter { isVisible(level: $0.level) }
        let pieces = snapshot.pieces.filter { isVisible(level: $0.level) }
        let labels = snapshot.labels.filter { isVisible(level: $0.level) }
        let dimensionLines = snapshot.dimensionLines.filter { isVisible(level: $0.level) }

        var groups: [PlanGroup] = []
        var topLevelGroupIds = Set<String>()
        if let homeXML {
            Self.collectGroups(
                in: homeXML.root,
                inheritedLevel: nil,
                isTopLevel: true,
                pieces: pieces,
                isVisible: isVisible,
                into: &groups,
                topLevelIds: &topLevelGroupIds
            )
        }

        let inputs = walls.map {
            WallGeometryInput(
                id: $0.id,
                start: $0.start,
                end: $0.end,
                thickness: $0.thickness,
                arcExtent: $0.arcExtent,
                wallAtStart: $0.wallAtStart,
                wallAtEnd: $0.wallAtEnd
            )
        }
        let wallOutlines = WallGeometry.outlines(inputs)

        var iconPaths: [String: String] = [:]
        if let homeXML {
            let visibleIds = Set(pieces.map(\.id))
            func walk(_ el: XElement) {
                for child in el.childElements {
                    if let id = child.attribute("id"), visibleIds.contains(id),
                       let path = child.attribute("planIcon") ?? child.attribute("icon") {
                        iconPaths[id] = path
                    }
                    if child.name == "furnitureGroup" { walk(child) }
                }
            }
            walk(homeXML.root)
        }

        return LevelSceneData(
            levels: sortedLevels,
            selectedLevelId: effectiveLevelId,
            rooms: rooms,
            walls: walls,
            wallOutlines: wallOutlines,
            pieces: pieces,
            groups: groups,
            topLevelGroupIds: topLevelGroupIds,
            labels: labels,
            dimensionLines: dimensionLines,
            pieceIconPaths: iconPaths
        )
    }

    private static func collectGroups(
        in parent: XElement,
        inheritedLevel: String?,
        isTopLevel: Bool,
        pieces: [HomePiece],
        isVisible: (String?) -> Bool,
        into groups: inout [PlanGroup],
        topLevelIds: inout Set<String>
    ) {
        for child in parent.childElements where child.name == "furnitureGroup" {
            let effectiveLevel = child.attribute("level") ?? inheritedLevel
            if isVisible(effectiveLevel), let id = child.attribute("id"), !id.isEmpty {
                let leafPieces = pieces.filter { $0.groupPath.contains(id) }
                let directChildIds = child.childElements.compactMap { el -> String? in
                    switch el.name {
                    case "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit", "furnitureGroup":
                        return el.attribute("id")
                    default:
                        return nil
                    }
                }
                let fallback = computeGroupBounds(from: leafPieces)
                let x = sh3dParseNumber(child.attribute("x")) ?? fallback.x
                let y = sh3dParseNumber(child.attribute("y")) ?? fallback.y
                let angle = sh3dParseNumber(child.attribute("angle")) ?? 0.0
                let width = sh3dParseNumber(child.attribute("width")) ?? fallback.width
                let depth = sh3dParseNumber(child.attribute("depth")) ?? fallback.depth
                let height = sh3dParseNumber(child.attribute("height")) ?? fallback.height
                let elevation = sh3dParseNumber(child.attribute("elevation")) ?? fallback.elevation

                groups.append(PlanGroup(
                    id: id,
                    name: child.attribute("name"),
                    level: effectiveLevel,
                    x: x,
                    y: y,
                    angle: angle,
                    width: max(1.0, width),
                    depth: max(1.0, depth),
                    height: max(1.0, height),
                    elevation: elevation,
                    directChildIds: directChildIds,
                    leafPieceIds: leafPieces.map(\.id)
                ))
                if isTopLevel {
                    topLevelIds.insert(id)
                }
            }
            collectGroups(
                in: child,
                inheritedLevel: effectiveLevel,
                isTopLevel: false,
                pieces: pieces,
                isVisible: isVisible,
                into: &groups,
                topLevelIds: &topLevelIds
            )
        }
    }

    private static func computeGroupBounds(from pieces: [HomePiece]) -> (
        x: Double, y: Double, width: Double, depth: Double, height: Double, elevation: Double
    ) {
        guard !pieces.isEmpty else { return (0, 0, 10, 10, 10, 0) }
        var minX = Double.infinity
        var maxX = -Double.infinity
        var minY = Double.infinity
        var maxY = -Double.infinity
        var minZ = Double.infinity
        var maxZ = -Double.infinity
        for p in pieces {
            for c in PlanGeometryMath.pieceCorners(p) {
                minX = min(minX, c.x)
                maxX = max(maxX, c.x)
                minY = min(minY, c.y)
                maxY = max(maxY, c.y)
            }
            minZ = min(minZ, p.elevation)
            maxZ = max(maxZ, p.elevation + p.height)
        }
        return (
            x: (minX + maxX) / 2.0,
            y: (minY + maxY) / 2.0,
            width: max(1.0, maxX - minX),
            depth: max(1.0, maxY - minY),
            height: max(1.0, maxZ - minZ),
            elevation: minZ.isFinite ? minZ : 0.0
        )
    }
}

struct DynamicWallDistances: Equatable, Sendable {
    struct RayHit: Equatable, Sendable {
        var from: PlanPoint
        var to: PlanPoint
        var distanceCm: Double
    }

    var center: PlanPoint
    var left: RayHit?
    var right: RayHit?
    var up: RayHit?
    var down: RayHit?
}

enum PlanGeometryMath {
    static func centroid(of points: [PlanPoint]) -> PlanPoint? {
        guard !points.isEmpty else { return nil }
        if points.count < 3 {
            let sx = points.reduce(0.0) { $0 + $1.x }
            let sy = points.reduce(0.0) { $0 + $1.y }
            return PlanPoint(x: sx / Double(points.count), y: sy / Double(points.count))
        }

        var doubleArea = 0.0
        var cx = 0.0
        var cy = 0.0
        for i in points.indices {
            let p0 = points[i]
            let p1 = points[(i + 1) % points.count]
            let cross = p0.x * p1.y - p1.x * p0.y
            doubleArea += cross
            cx += (p0.x + p1.x) * cross
            cy += (p0.y + p1.y) * cross
        }
        if abs(doubleArea) < 1e-6 {
            let sx = points.reduce(0.0) { $0 + $1.x }
            let sy = points.reduce(0.0) { $0 + $1.y }
            return PlanPoint(x: sx / Double(points.count), y: sy / Double(points.count))
        }
        let factor = 1.0 / (3.0 * doubleArea)
        return PlanPoint(x: cx * factor, y: cy * factor)
    }

    static func boxCorners(x: Double, y: Double, width: Double, depth: Double, angle: Double) -> [PlanPoint] {
        let hw = width / 2.0
        let hd = depth / 2.0
        let c = cos(angle)
        let s = sin(angle)
        let localCorners = [
            (-hw, -hd),
            (hw, -hd),
            (hw, hd),
            (-hw, hd),
        ]
        return localCorners.map { lx, ly in
            PlanPoint(
                x: x + lx * c - ly * s,
                y: y + lx * s + ly * c
            )
        }
    }

    static func pieceCorners(_ piece: HomePiece) -> [PlanPoint] {
        boxCorners(x: piece.x, y: piece.y, width: piece.width, depth: piece.depth, angle: piece.angle)
    }

    static func groupCorners(_ group: PlanGroup) -> [PlanPoint] {
        boxCorners(x: group.x, y: group.y, width: group.width, depth: group.depth, angle: group.angle)
    }

    /// World positions of the 4 SH3D handles:
    /// topLeft = rotate, topRight = elevation, bottomLeft = height, bottomRight = resize (width/depth).
    static func pieceHandlePositions(_ piece: HomePiece) -> (
        rotate: PlanPoint,
        elevation: PlanPoint,
        height: PlanPoint,
        resize: PlanPoint
    ) {
        let corners = pieceCorners(piece)
        return (
            rotate: corners[0],
            elevation: corners[1],
            height: corners[3],
            resize: corners[2]
        )
    }

    static func groupHandlePositions(_ group: PlanGroup) -> (
        rotate: PlanPoint,
        elevation: PlanPoint,
        height: PlanPoint,
        resize: PlanPoint
    ) {
        let corners = groupCorners(group)
        return (
            rotate: corners[0],
            elevation: corners[1],
            height: corners[3],
            resize: corners[2]
        )
    }

    static func boxContains(
        x: Double,
        y: Double,
        width: Double,
        depth: Double,
        angle: Double,
        point: PlanPoint,
        tolerance: Double = 0
    ) -> Bool {
        let dx = point.x - x
        let dy = point.y - y
        let c = cos(-angle)
        let s = sin(-angle)
        let lx = dx * c - dy * s
        let ly = dx * s + dy * c
        return abs(lx) <= width / 2.0 + tolerance && abs(ly) <= depth / 2.0 + tolerance
    }

    static func pieceContains(_ piece: HomePiece, point: PlanPoint, tolerance: Double = 0) -> Bool {
        boxContains(x: piece.x, y: piece.y, width: piece.width, depth: piece.depth, angle: piece.angle, point: point, tolerance: tolerance)
    }

    static func groupContains(_ group: PlanGroup, point: PlanPoint, tolerance: Double = 0) -> Bool {
        boxContains(x: group.x, y: group.y, width: group.width, depth: group.depth, angle: group.angle, point: point, tolerance: tolerance)
    }

    /// Computes live preview overrides for all leaf pieces inside `group` when the group transforms from `initial` to `next`.
    static func transformGroupChildren(
        _ group: PlanGroup,
        from initial: PieceOverride,
        to next: PieceOverride,
        scene: LevelSceneData,
        baseOverrides: [String: PieceOverride] = [:]
    ) -> [String: PieceOverride] {
        var result: [String: PieceOverride] = [:]
        let dA = next.angle - initial.angle
        let sx = next.width / max(0.01, initial.width)
        let sy = next.depth / max(0.01, initial.depth)
        let sz = next.height / max(0.01, initial.height)
        let dElev = next.elevation - initial.elevation
        let isPureTranslateOrRotate = abs(sx - 1.0) < 1e-6 && abs(sy - 1.0) < 1e-6

        let cosI = cos(-initial.angle)
        let sinI = sin(-initial.angle)
        let cosN = cos(next.angle)
        let sinN = sin(next.angle)

        for leafId in group.leafPieceIds {
            guard let piece = scene.pieces.first(where: { $0.id == leafId }) else { continue }
            var ov = baseOverrides[leafId] ?? PieceOverride(from: piece)
            let dx = ov.x - initial.x
            let dy = ov.y - initial.y

            if isPureTranslateOrRotate {
                let c = cos(dA)
                let s = sin(dA)
                ov.x = next.x + dx * c - dy * s
                ov.y = next.y + dx * s + dy * c
                ov.angle += dA
            } else {
                let lx = dx * cosI - dy * sinI
                let ly = dx * sinI + dy * cosI
                let slx = lx * sx
                let sly = ly * sy
                ov.x = next.x + slx * cosN - sly * sinN
                ov.y = next.y + slx * sinN + sly * cosN
                ov.angle += dA
                ov.width = max(1.0, ov.width * sx)
                ov.depth = max(1.0, ov.depth * sy)
            }
            ov.height = max(1.0, ov.height * sz)
            ov.elevation = max(0.0, ov.elevation + dElev)
            result[leafId] = ov
        }
        return result
    }

    static func distanceToSegment(point: PlanPoint, a: PlanPoint, b: PlanPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        guard lenSq > 1e-12 else { return hypot(point.x - a.x, point.y - a.y) }
        let t = max(0.0, min(1.0, ((point.x - a.x) * dx + (point.y - a.y) * dy) / lenSq))
        let px = a.x + t * dx
        let py = a.y + t * dy
        return hypot(point.x - px, point.y - py)
    }

    static func hitTestHandle(
        screenPoint: CGPoint,
        selection: Set<String>,
        scene: LevelSceneData,
        viewport: PlanViewport,
        pieceOverrides: [String: PieceOverride],
        wallOverrides: [String: WallEndpointOverride] = [:],
        roomOverrides: [String: [PlanPoint]] = [:]
    ) -> PlanHandleKind? {
        guard selection.count == 1, let id = selection.first else { return nil }
        let hitRadius: Double = 9.0

        if let rawPiece = scene.pieces.first(where: { $0.id == id }) {
            let piece = pieceOverrides[id]?.applied(to: rawPiece) ?? rawPiece
            let handles = pieceHandlePositions(piece)
            let candidates: [(PlanHandleKind, PlanPoint)] = [
                (.pieceRotate(pieceId: id), handles.rotate),
                (.pieceElevation(pieceId: id), handles.elevation),
                (.pieceHeight(pieceId: id), handles.height),
                (.pieceResize(pieceId: id), handles.resize),
            ]
            for (kind, worldPos) in candidates {
                let sp = viewport.screenPoint(for: worldPos)
                if hypot(screenPoint.x - sp.x, screenPoint.y - sp.y) <= hitRadius {
                    return kind
                }
            }
        } else if let rawGroup = scene.group(id: id) {
            let group = pieceOverrides[id]?.applied(to: rawGroup) ?? rawGroup
            let handles = groupHandlePositions(group)
            let candidates: [(PlanHandleKind, PlanPoint)] = [
                (.pieceRotate(pieceId: id), handles.rotate),
                (.pieceElevation(pieceId: id), handles.elevation),
                (.pieceHeight(pieceId: id), handles.height),
                (.pieceResize(pieceId: id), handles.resize),
            ]
            for (kind, worldPos) in candidates {
                let sp = viewport.screenPoint(for: worldPos)
                if hypot(screenPoint.x - sp.x, screenPoint.y - sp.y) <= hitRadius {
                    return kind
                }
            }
        } else if let wall = scene.walls.first(where: { $0.id == id }) {
            let ov = wallOverrides[id]
            let s = viewport.screenPoint(for: ov?.start ?? wall.start)
            if hypot(screenPoint.x - s.x, screenPoint.y - s.y) <= hitRadius {
                return .wallStart(wallId: id)
            }
            let e = viewport.screenPoint(for: ov?.end ?? wall.end)
            if hypot(screenPoint.x - e.x, screenPoint.y - e.y) <= hitRadius {
                return .wallEnd(wallId: id)
            }
        } else if let room = scene.rooms.first(where: { $0.id == id }) {
            let pts = roomOverrides[id] ?? room.points
            for (idx, pt) in pts.enumerated() {
                let sp = viewport.screenPoint(for: pt)
                if hypot(screenPoint.x - sp.x, screenPoint.y - sp.y) <= hitRadius {
                    return .roomVertex(roomId: id, index: idx)
                }
            }
        }

        return nil
    }

    /// Hit-tests in priority order: furniture > doorOrWindow > the thin line / text of dimension lines and labels >
    /// wall > room > then the frame of a selected group and the full text box of labels and dimension lines.
    /// Dimension lines and labels are tested before walls only along their own stroke or text (4 px), so a click on
    /// their line or text stays precise while a click elsewhere on the wall or the room selects the wall or the room.
    /// Pieces belonging to a furnitureGroup resolve to their outermost group id.
    static func hitTest(
        worldPoint: PlanPoint,
        scene: LevelSceneData,
        scale: Double,
        pieceOverrides: [String: PieceOverride] = [:],
        wallOverrides: [String: WallEndpointOverride] = [:],
        roomOverrides: [String: [PlanPoint]] = [:],
        labelOverrides: [String: PlanPoint] = [:],
        dimensionOverrides: [String: PlanSegmentOverride] = [:],
        selectedIds: Set<String> = []
    ) -> String? {
        let safeScale = max(scale, 0.05)
        let pieceTolerance = max(0.0, 2.0 / safeScale)

        // 1. Furniture (non-doorOrWindow pieces)
        for piece in scene.pieces.reversed() where piece.kind != .doorOrWindow {
            let adjusted = pieceOverrides[piece.id]?.applied(to: piece) ?? piece
            if pieceContains(adjusted, point: worldPoint, tolerance: pieceTolerance) {
                return piece.groupPath.first ?? piece.id
            }
        }

        // 2. Doors and windows
        for piece in scene.pieces.reversed() where piece.kind == .doorOrWindow {
            let adjusted = pieceOverrides[piece.id]?.applied(to: piece) ?? piece
            if pieceContains(adjusted, point: worldPoint, tolerance: pieceTolerance) {
                return piece.groupPath.first ?? piece.id
            }
        }

        // 3. Dimension lines: their line and end ticks only (4 px), so a cote drawn over a wall stays clickable.
        let dimTolerance = 4.0 / safeScale
        for dim in scene.dimensionLines.reversed() {
            let p1 = dimensionLineStart(dim, overrides: dimensionOverrides)
            let p2 = dimensionLineEnd(dim, overrides: dimensionOverrides)
            guard hitDimensionLine(worldPoint, p1: p1, p2: p2, tolerance: dimTolerance) else { continue }
            return dim.id
        }

        // 4. Labels: their text only
        for label in scene.labels.reversed() {
            if hitLabel(worldPoint, label: label, overrides: labelOverrides, scale: safeScale) {
                return label.id
            }
        }

        // 4b. Selected top-level group bounding box (clicking inside a group's dashed frame)
        for group in scene.groups.reversed() where scene.topLevelGroupIds.contains(group.id) && selectedIds.contains(group.id) {
            let adjusted = pieceOverrides[group.id]?.applied(to: group) ?? group
            if groupContains(adjusted, point: worldPoint, tolerance: pieceTolerance) {
                return group.id
            }
        }

        // 5. Walls
        let outlines = scene.effectiveWallOutlines(overrides: wallOverrides)
        for wall in scene.walls.reversed() {
            if let outline = outlines[wall.id], outline.count >= 3,
               Polygon2D.contains(outline, worldPoint) {
                return wall.id
            }
        }

        // 6. Rooms
        for room in scene.rooms.reversed() {
            let pts = roomOverrides[room.id] ?? room.points
            if pts.count >= 3, Polygon2D.contains(pts, worldPoint) {
                return room.id
            }
        }

        // 7. Dimension lines body and labels text box (fallback when they do not cover a wall or a room)
        for dim in scene.dimensionLines.reversed() {
            let p1 = dimensionLineStart(dim, overrides: dimensionOverrides)
            let p2 = dimensionLineEnd(dim, overrides: dimensionOverrides)
            if hitDimensionLine(worldPoint, p1: p1, p2: p2, tolerance: 7.0 / safeScale) {
                return dim.id
            }
        }
        for label in scene.labels.reversed() {
            if hitLabelBox(worldPoint, label: label, overrides: labelOverrides, scale: safeScale) {
                return label.id
            }
        }

        return nil
    }

    /// First point of the measurement line of a dimension line, with preview overrides applied.
    private static func dimensionLineStart(
        _ dim: HomeDimensionLine,
        overrides: [String: PlanSegmentOverride]
    ) -> PlanPoint {
        let seg = overrides[dim.id] ?? PlanSegmentOverride(start: dim.start, end: dim.end)
        let dx = seg.end.x - seg.start.x
        let dy = seg.end.y - seg.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return seg.start }
        return PlanPoint(x: seg.start.x - dy / length * dim.offset, y: seg.start.y + dx / length * dim.offset)
    }

    /// Second point of the measurement line of a dimension line, with preview overrides applied.
    private static func dimensionLineEnd(
        _ dim: HomeDimensionLine,
        overrides: [String: PlanSegmentOverride]
    ) -> PlanPoint {
        let seg = overrides[dim.id] ?? PlanSegmentOverride(start: dim.start, end: dim.end)
        let dx = seg.end.x - seg.start.x
        let dy = seg.end.y - seg.start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return seg.end }
        return PlanPoint(x: seg.end.x - dy / length * dim.offset, y: seg.end.y + dx / length * dim.offset)
    }

    /// True when the point is on the measurement line or on one of its two end ticks.
    private static func hitDimensionLine(
        _ point: PlanPoint,
        p1: PlanPoint,
        p2: PlanPoint,
        tolerance: Double
    ) -> Bool {
        if distanceToSegment(point: point, a: p1, b: p2) <= tolerance {
            return true
        }
        let tick = tolerance * 2.0
        for origin in [p1, p2] {
            let dx = origin.x - point.x
            let dy = origin.y - point.y
            if hypot(dx, dy) <= tick {
                return true
            }
        }
        return false
    }

    /// Bounding half sizes of a label, in cm.
    private static func labelHalfExtents(_ label: HomeLabel, scale: Double) -> (halfW: Double, halfH: Double) {
        let halfW = max(24.0, Double(max(label.text.count, 3)) * 3.6) / scale
        let halfH = 11.0 / scale
        return (halfW, halfH)
    }

    /// True when the point is on the text of the label (its text box shrunk by the 4 px tolerance).
    private static func hitLabel(
        _ point: PlanPoint,
        label: HomeLabel,
        overrides: [String: PlanPoint],
        scale: Double
    ) -> Bool {
        let pos = overrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
        let extents = labelHalfExtents(label, scale: scale)
        let margin = 4.0 / scale
        return abs(point.x - pos.x) <= max(0.0, extents.halfW - margin)
            && abs(point.y - pos.y) <= max(0.0, extents.halfH - margin)
    }

    /// True when the point is anywhere in the text box of the label.
    private static func hitLabelBox(
        _ point: PlanPoint,
        label: HomeLabel,
        overrides: [String: PlanPoint],
        scale: Double
    ) -> Bool {
        let pos = overrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
        let extents = labelHalfExtents(label, scale: scale)
        return abs(point.x - pos.x) <= extents.halfW && abs(point.y - pos.y) <= extents.halfH
    }

    // MARK: - Marquee Rect Intersection

    static func elementsIntersectingRect(
        _ rect: CGRect,
        scene: LevelSceneData,
        scale: Double,
        pieceOverrides: [String: PieceOverride] = [:],
        wallOverrides: [String: WallEndpointOverride] = [:],
        roomOverrides: [String: [PlanPoint]] = [:],
        labelOverrides: [String: PlanPoint] = [:],
        dimensionOverrides: [String: PlanSegmentOverride] = [:]
    ) -> Set<String> {
        let minX = Double(rect.minX)
        let maxX = Double(rect.maxX)
        let minY = Double(rect.minY)
        let maxY = Double(rect.maxY)
        let worldRect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        var hits = Set<String>()

        for piece in scene.pieces {
            let adjusted = pieceOverrides[piece.id]?.applied(to: piece) ?? piece
            let corners = pieceCorners(adjusted)
            if polygonIntersectsRect(corners, rect: worldRect) {
                hits.insert(piece.groupPath.first ?? piece.id)
            }
        }

        let outlines = scene.effectiveWallOutlines(overrides: wallOverrides)
        for wall in scene.walls {
            if let outline = outlines[wall.id], outline.count >= 3 {
                if polygonIntersectsRect(outline, rect: worldRect) {
                    hits.insert(wall.id)
                }
            } else {
                let ov = wallOverrides[wall.id]
                if segmentIntersectsRect(ov?.start ?? wall.start, ov?.end ?? wall.end, rect: worldRect) {
                    hits.insert(wall.id)
                }
            }
        }

        for room in scene.rooms {
            let pts = roomOverrides[room.id] ?? room.points
            if pts.count >= 3, polygonIntersectsRect(pts, rect: worldRect) {
                hits.insert(room.id)
            }
        }

        let safeScale = max(scale, 0.05)
        for label in scene.labels {
            let pos = labelOverrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
            let halfW = max(24.0, Double(max(label.text.count, 3)) * 3.6) / safeScale
            let halfH = 11.0 / safeScale
            let labelRect = CGRect(x: pos.x - halfW, y: pos.y - halfH, width: halfW * 2.0, height: halfH * 2.0)
            if worldRect.intersects(labelRect) {
                hits.insert(label.id)
            }
        }

        for dim in scene.dimensionLines {
            let seg = dimensionOverrides[dim.id] ?? PlanSegmentOverride(start: dim.start, end: dim.end)
            let dx = seg.end.x - seg.start.x
            let dy = seg.end.y - seg.start.y
            let length = hypot(dx, dy)
            guard length > 1e-6 else { continue }
            let nx = -dy / length
            let ny = dx / length
            let p1 = PlanPoint(x: seg.start.x + dim.offset * nx, y: seg.start.y + dim.offset * ny)
            let p2 = PlanPoint(x: seg.end.x + dim.offset * nx, y: seg.end.y + dim.offset * ny)
            if segmentIntersectsRect(p1, p2, rect: worldRect) {
                hits.insert(dim.id)
            }
        }

        return hits
    }

    private static func polygonIntersectsRect(_ poly: [PlanPoint], rect: CGRect) -> Bool {
        guard poly.count >= 3 else { return false }
        for pt in poly {
            if rect.contains(CGPoint(x: pt.x, y: pt.y)) {
                return true
            }
        }
        let rectCorners = [
            PlanPoint(x: Double(rect.minX), y: Double(rect.minY)),
            PlanPoint(x: Double(rect.maxX), y: Double(rect.minY)),
            PlanPoint(x: Double(rect.maxX), y: Double(rect.maxY)),
            PlanPoint(x: Double(rect.minX), y: Double(rect.maxY)),
        ]
        for corner in rectCorners {
            if Polygon2D.contains(poly, corner) {
                return true
            }
        }
        for i in poly.indices {
            let a = poly[i]
            let b = poly[(i + 1) % poly.count]
            if segmentIntersectsRect(a, b, rect: rect) {
                return true
            }
        }
        return false
    }

    private static func segmentIntersectsRect(_ a: PlanPoint, _ b: PlanPoint, rect: CGRect) -> Bool {
        if rect.contains(CGPoint(x: a.x, y: a.y)) || rect.contains(CGPoint(x: b.x, y: b.y)) {
            return true
        }
        let minX = Double(rect.minX), maxX = Double(rect.maxX)
        let minY = Double(rect.minY), maxY = Double(rect.maxY)
        if max(a.x, b.x) < minX || min(a.x, b.x) > maxX || max(a.y, b.y) < minY || min(a.y, b.y) > maxY {
            return false
        }
        let r0 = PlanPoint(x: minX, y: minY)
        let r1 = PlanPoint(x: maxX, y: minY)
        let r2 = PlanPoint(x: maxX, y: maxY)
        let r3 = PlanPoint(x: minX, y: maxY)
        return segmentsIntersect(a, b, r0, r1)
            || segmentsIntersect(a, b, r1, r2)
            || segmentsIntersect(a, b, r2, r3)
            || segmentsIntersect(a, b, r3, r0)
    }

    private static func segmentsIntersect(_ a: PlanPoint, _ b: PlanPoint, _ c: PlanPoint, _ d: PlanPoint) -> Bool {
        func ccw(_ p1: PlanPoint, _ p2: PlanPoint, _ p3: PlanPoint) -> Double {
            (p2.x - p1.x) * (p3.y - p1.y) - (p2.y - p1.y) * (p3.x - p1.x)
        }
        let d1 = ccw(c, d, a)
        let d2 = ccw(c, d, b)
        let d3 = ccw(a, b, c)
        let d4 = ccw(a, b, d)
        if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) {
            return true
        }
        func onSeg(_ p: PlanPoint, _ q: PlanPoint, _ r: PlanPoint) -> Bool {
            q.x <= max(p.x, r.x) + 1e-9 && q.x >= min(p.x, r.x) - 1e-9 &&
            q.y <= max(p.y, r.y) + 1e-9 && q.y >= min(p.y, r.y) - 1e-9
        }
        if abs(d1) < 1e-9 && onSeg(c, a, d) { return true }
        if abs(d2) < 1e-9 && onSeg(c, b, d) { return true }
        if abs(d3) < 1e-9 && onSeg(a, c, b) { return true }
        if abs(d4) < 1e-9 && onSeg(a, d, b) { return true }
        return false
    }

    /// Axis-aligned wall distances from the rotated piece bounding box edges in 4 cardinal directions.
    static func wallDistances(for piece: HomePiece, wallOutlines: [String: [PlanPoint]]) -> DynamicWallDistances {
        wallDistances(
            center: PlanPoint(x: piece.x, y: piece.y),
            width: piece.width,
            depth: piece.depth,
            angle: piece.angle,
            wallOutlines: wallOutlines
        )
    }

    static func wallDistances(
        center: PlanPoint,
        width: Double,
        depth: Double,
        angle: Double,
        wallOutlines: [String: [PlanPoint]]
    ) -> DynamicWallDistances {
        let c = abs(cos(angle))
        let s = abs(sin(angle))
        let halfW = (width * c + depth * s) / 2.0
        let halfD = (width * s + depth * c) / 2.0

        let leftStart = PlanPoint(x: center.x - halfW, y: center.y)
        let rightStart = PlanPoint(x: center.x + halfW, y: center.y)
        let upStart = PlanPoint(x: center.x, y: center.y - halfD)
        let downStart = PlanPoint(x: center.x, y: center.y + halfD)

        var minLeft: Double?
        var minRight: Double?
        var minUp: Double?
        var minDown: Double?

        for outline in wallOutlines.values where outline.count >= 2 {
            for i in outline.indices {
                let p1 = outline[i]
                let p2 = outline[(i + 1) % outline.count]

                // Horizontal rays at y = center.y
                let y = center.y
                if (p1.y <= y && p2.y > y) || (p2.y <= y && p1.y > y) {
                    let t = (y - p1.y) / (p2.y - p1.y)
                    let ix = p1.x + t * (p2.x - p1.x)
                    if ix <= leftStart.x {
                        let d = leftStart.x - ix
                        if minLeft == nil || d < minLeft! { minLeft = d }
                    }
                    if ix >= rightStart.x {
                        let d = ix - rightStart.x
                        if minRight == nil || d < minRight! { minRight = d }
                    }
                } else if abs(p1.y - y) < 1e-6 && abs(p2.y - y) < 1e-6 {
                    for ix in [p1.x, p2.x] {
                        if ix <= leftStart.x {
                            let d = leftStart.x - ix
                            if minLeft == nil || d < minLeft! { minLeft = d }
                        }
                        if ix >= rightStart.x {
                            let d = ix - rightStart.x
                            if minRight == nil || d < minRight! { minRight = d }
                        }
                    }
                }

                // Vertical rays at x = center.x
                let x = center.x
                if (p1.x <= x && p2.x > x) || (p2.x <= x && p1.x > x) {
                    let t = (x - p1.x) / (p2.x - p1.x)
                    let iy = p1.y + t * (p2.y - p1.y)
                    if iy <= upStart.y {
                        let d = upStart.y - iy
                        if minUp == nil || d < minUp! { minUp = d }
                    }
                    if iy >= downStart.y {
                        let d = iy - downStart.y
                        if minDown == nil || d < minDown! { minDown = d }
                    }
                } else if abs(p1.x - x) < 1e-6 && abs(p2.x - x) < 1e-6 {
                    for iy in [p1.y, p2.y] {
                        if iy <= upStart.y {
                            let d = upStart.y - iy
                            if minUp == nil || d < minUp! { minUp = d }
                        }
                        if iy >= downStart.y {
                            let d = iy - downStart.y
                            if minDown == nil || d < minDown! { minDown = d }
                        }
                    }
                }
            }
        }

        return DynamicWallDistances(
            center: center,
            left: minLeft.map { DynamicWallDistances.RayHit(from: leftStart, to: PlanPoint(x: leftStart.x - $0, y: leftStart.y), distanceCm: $0) },
            right: minRight.map { DynamicWallDistances.RayHit(from: rightStart, to: PlanPoint(x: rightStart.x + $0, y: rightStart.y), distanceCm: $0) },
            up: minUp.map { DynamicWallDistances.RayHit(from: upStart, to: PlanPoint(x: upStart.x, y: upStart.y - $0), distanceCm: $0) },
            down: minDown.map { DynamicWallDistances.RayHit(from: downStart, to: PlanPoint(x: downStart.x, y: downStart.y + $0), distanceCm: $0) }
        )
    }
}

enum PlanFormatters {
    static func areaM2(_ areaCm2: Double) -> String {
        let m2 = areaCm2 / 10_000.0
        return String(format: "%.2f", m2).replacingOccurrences(of: ".", with: ",") + " m²"
    }

    static func length(_ cm: Double, unit: LengthUnit) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR")
        switch unit {
        case .mm:
            f.maximumFractionDigits = 0
            return (f.string(from: NSNumber(value: cm * 10)) ?? "") + " mm"
        case .cm:
            f.maximumFractionDigits = 1
            return (f.string(from: NSNumber(value: cm)) ?? "") + " cm"
        case .m:
            f.maximumFractionDigits = 3
            return (f.string(from: NSNumber(value: cm / 100)) ?? "") + " m"
        }
    }

    @MainActor
    static func cm(_ value: Double, decimalsIfNeeded: Bool = false) -> String {
        AppPreferences.shared.format(value)
    }

    static func numberField(_ value: Double) -> String {
        if abs(value - value.rounded()) < 0.005 {
            return "\(Int(value.rounded()))"
        }
        return String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",")
    }

    static func parseNumber(_ text: String) -> Double? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let v = Double(normalized), v.isFinite else { return nil }
        return v
    }

    static func color(fromARGB value: UInt32?) -> Color {
        guard let value else { return .white }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        return Color(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }

    static func argb(from color: Color) -> UInt32 {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? .white
        let r = UInt32(max(0, min(255, (nsColor.redComponent * 255.0).rounded())))
        let g = UInt32(max(0, min(255, (nsColor.greenComponent * 255.0).rounded())))
        let b = UInt32(max(0, min(255, (nsColor.blueComponent * 255.0).rounded())))
        return 0xFF000000 | (r << 16) | (g << 8) | b
    }

    static func argb(fromHex hex: String) -> UInt32? {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") { cleaned.removeFirst() }
        if cleaned.count == 6, let rgb = UInt32(cleaned, radix: 16) {
            return 0xFF000000 | rgb
        }
        if cleaned.count == 8, let argb = UInt32(cleaned, radix: 16) {
            return argb
        }
        return nil
    }
}
#endif
