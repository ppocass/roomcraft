#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

struct PlanCanvasView: View {
    let scene: LevelSceneData
    let viewport: PlanViewport
    let selection: Set<String>
    let hoveredElementId: String?
    let toolMode: PlanToolMode
    let showGrid: Bool
    let lengthUnit: LengthUnit
    let pieceOverrides: [String: PieceOverride]
    let wallOverrides: [String: WallEndpointOverride]
    let roomOverrides: [String: [PlanPoint]]
    let labelOverrides: [String: PlanPoint]
    let dimensionOverrides: [String: PlanSegmentOverride]
    let dynamicDistances: DynamicWallDistances?
    let overlayPreview: PlanOverlayPreview
    /// Piece id -> icon drawn inside the piece rectangle (SH3D "catalog icon" plan rendering).
    var pieceImages: [String: NSImage] = [:]
    var background: PlanBackgroundDrawing? = nil

    private static let gridMinorColor = Color(red: 0xEE / 255.0, green: 0xEE / 255.0, blue: 0xEE / 255.0)
    private static let gridMajorColor = Color(red: 0xDD / 255.0, green: 0xDD / 255.0, blue: 0xDD / 255.0)
    private static let roomFillColor = Color(red: 0xF3 / 255.0, green: 0xEF / 255.0, blue: 0xE6 / 255.0)
    private static let wallFillColor = Color(red: 0x3A / 255.0, green: 0x3A / 255.0, blue: 0x3A / 255.0)
    private static let furnitureFillColor = Color(red: 0xE8 / 255.0, green: 0xE2 / 255.0, blue: 0xD6 / 255.0)
    private static let furnitureStrokeColor = Color(red: 0x8A / 255.0, green: 0x7F / 255.0, blue: 0x6E / 255.0)
    private static let alignmentPinkColor = Color(red: 1.0, green: 0x2D / 255.0, blue: 0x7A / 255.0)

    var body: some View {
        Canvas { context, size in
            let effectiveWallOutlines = scene.effectiveWallOutlines(overrides: wallOverrides)
            drawBackground(in: &context, size: size)
            if showGrid {
                drawGrid(in: &context, size: size)
            }
            if let background {
                let a = viewport.screenPoint(for: PlanPoint(x: background.worldRect.minX, y: background.worldRect.minY))
                let b = viewport.screenPoint(for: PlanPoint(x: background.worldRect.maxX, y: background.worldRect.maxY))
                var layer = context
                layer.opacity = 0.5
                layer.draw(layer.resolve(Image(nsImage: background.image)),
                           in: CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)))
            }
            drawRooms(in: &context)
            drawWalls(outlines: effectiveWallOutlines, in: &context)
            drawPieces(in: &context)
            drawGhostPieces(in: &context)
            drawLabels(in: &context)
            drawDimensionLines(in: &context)
            drawGroupSelectionFrames(in: &context)
            drawHoverOutline(outlines: effectiveWallOutlines, in: &context)
            drawOverlayPreview(in: &context)
            drawMarqueeSelection(in: &context)
            drawSnapGuides(in: &context)
            if let dynamicDistances {
                drawDynamicDistances(dynamicDistances, in: &context)
            }
            if toolMode == .select && selection.count == 1 {
                drawSelectionHandles(in: &context)
            }
            if let bubble = overlayPreview.valueBubble {
                drawValueBubble(bubble, canvasSize: size, in: &context)
            }
        }
        .background(Color.white)
    }

    private func drawBackground(in context: inout GraphicsContext, size: CGSize) {
        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
    }

    private func drawGrid(in context: inout GraphicsContext, size: CGSize) {
        let topLeft = viewport.worldPoint(for: .zero)
        let bottomRight = viewport.worldPoint(for: CGPoint(x: size.width, y: size.height))
        let minX = min(topLeft.x, bottomRight.x)
        let maxX = max(topLeft.x, bottomRight.x)
        let minY = min(topLeft.y, bottomRight.y)
        let maxY = max(topLeft.y, bottomRight.y)

        // 10 cm minor grid (draw when spacing >= 2 px to stay crisp when zoomed far out)
        if 10.0 * viewport.scale >= 2.0 {
            var minorPath = Path()
            let startX = (minX / 10.0).rounded(.down) * 10.0
            let startY = (minY / 10.0).rounded(.down) * 10.0
            var x = startX
            while x <= maxX {
                let sx = x * viewport.scale + viewport.offset.x
                minorPath.move(to: CGPoint(x: sx, y: 0))
                minorPath.addLine(to: CGPoint(x: sx, y: size.height))
                x += 10.0
            }
            var y = startY
            while y <= maxY {
                let sy = y * viewport.scale + viewport.offset.y
                minorPath.move(to: CGPoint(x: 0, y: sy))
                minorPath.addLine(to: CGPoint(x: size.width, y: sy))
                y += 10.0
            }
            context.stroke(minorPath, with: .color(Self.gridMinorColor), lineWidth: 1.0)
        }

        // 1 m (100 cm) major grid
        if 100.0 * viewport.scale >= 2.0 {
            var majorPath = Path()
            let startX = (minX / 100.0).rounded(.down) * 100.0
            let startY = (minY / 100.0).rounded(.down) * 100.0
            var x = startX
            while x <= maxX {
                let sx = x * viewport.scale + viewport.offset.x
                majorPath.move(to: CGPoint(x: sx, y: 0))
                majorPath.addLine(to: CGPoint(x: sx, y: size.height))
                x += 100.0
            }
            var y = startY
            while y <= maxY {
                let sy = y * viewport.scale + viewport.offset.y
                majorPath.move(to: CGPoint(x: 0, y: sy))
                majorPath.addLine(to: CGPoint(x: size.width, y: sy))
                y += 100.0
            }
            context.stroke(majorPath, with: .color(Self.gridMajorColor), lineWidth: 1.0)
        }
    }

    private func drawRooms(in context: inout GraphicsContext) {
        for room in scene.rooms {
            let pts = roomOverrides[room.id] ?? room.points
            guard pts.count >= 3 else { continue }
            var path = Path()
            let first = viewport.screenPoint(for: pts[0])
            path.move(to: first)
            for p in pts.dropFirst() {
                path.addLine(to: viewport.screenPoint(for: p))
            }
            path.closeSubpath()

            context.fill(path, with: .color(Self.roomFillColor))

            if selection.contains(room.id) {
                context.stroke(path, with: .color(.accentColor), lineWidth: 2.0)
            }

            if let centroid = PlanGeometryMath.centroid(of: pts) {
                let center = viewport.screenPoint(for: centroid)
                let areaText = PlanFormatters.areaM2(Polygon2D.area(pts))
                let roomName = room.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let labelString = roomName.isEmpty ? areaText : "\(roomName)\n\(areaText)"
                let text = Text(labelString)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(red: 0x4A / 255.0, green: 0x45 / 255.0, blue: 0x3D / 255.0))
                context.draw(
                    context.resolve(text),
                    at: center,
                    anchor: .center
                )
            }
        }
    }

    private func drawWalls(outlines: [String: [PlanPoint]], in context: inout GraphicsContext) {
        for wall in scene.walls {
            guard let outline = outlines[wall.id], outline.count >= 3 else { continue }
            var path = Path()
            path.move(to: viewport.screenPoint(for: outline[0]))
            for p in outline.dropFirst() {
                path.addLine(to: viewport.screenPoint(for: p))
            }
            path.closeSubpath()

            context.fill(path, with: .color(Self.wallFillColor))
            if selection.contains(wall.id) {
                context.stroke(path, with: .color(.accentColor), lineWidth: 2.0)
            }
        }
    }

    private func drawPieces(in context: inout GraphicsContext) {
        for piece in scene.pieces where piece.kind == .doorOrWindow {
            drawSinglePiece(pieceOverrides[piece.id]?.applied(to: piece) ?? piece, isGhost: false, in: &context)
        }
        for piece in scene.pieces where piece.kind != .doorOrWindow {
            drawSinglePiece(pieceOverrides[piece.id]?.applied(to: piece) ?? piece, isGhost: false, in: &context)
        }
    }

    private func drawGhostPieces(in context: inout GraphicsContext) {
        for piece in overlayPreview.ghostPieces {
            drawSinglePiece(piece, isGhost: true, in: &context)
        }
    }

    private func drawSinglePiece(_ piece: HomePiece, isGhost: Bool, in context: inout GraphicsContext) {
        let center = viewport.screenPoint(for: PlanPoint(x: piece.x, y: piece.y))
        let w = piece.width * viewport.scale
        let d = piece.depth * viewport.scale
        let rect = CGRect(x: -w / 2.0, y: -d / 2.0, width: w, height: d)
        let isSelected = isGhost || selection.contains(piece.id)
        let alpha: Double = isGhost ? 0.65 : (piece.visible ? 1.0 : 0.35)

        context.drawLayer { layer in
            layer.opacity = alpha
            layer.translateBy(x: center.x, y: center.y)
            layer.rotate(by: Angle(radians: piece.angle))

            let boxPath = Path(rect)
            if piece.kind == .doorOrWindow {
                layer.fill(boxPath, with: .color(.white))
                layer.stroke(
                    boxPath,
                    with: .color(isSelected ? .accentColor : Self.wallFillColor),
                    lineWidth: isSelected ? 2.0 : 1.0
                )

                if w > 1.0 {
                    var arc = Path()
                    let segments = 20
                    let hinge = CGPoint(x: piece.modelMirrored ? w / 2.0 : -w / 2.0, y: d / 2.0)
                    let startRad = piece.modelMirrored ? (.pi / 2.0) : 0.0
                    let endRad = piece.modelMirrored ? .pi : (.pi / 2.0)
                    for i in 0...segments {
                        let t = Double(i) / Double(segments)
                        let theta = startRad + t * (endRad - startRad)
                        let pt = CGPoint(x: hinge.x + w * cos(theta), y: hinge.y + w * sin(theta))
                        if i == 0 {
                            arc.move(to: pt)
                        } else {
                            arc.addLine(to: pt)
                        }
                    }
                    layer.stroke(
                        arc,
                        with: .color(isSelected ? .accentColor : Self.wallFillColor),
                        lineWidth: 0.75
                    )
                }
            } else {
                layer.fill(boxPath, with: .color(Self.furnitureFillColor))
                if !piece.visible {
                    layer.stroke(
                        boxPath,
                        with: .color(isSelected ? .accentColor : Self.furnitureStrokeColor),
                        style: StrokeStyle(lineWidth: isSelected ? 2.0 : 1.0, dash: [4, 3])
                    )
                } else {
                    layer.stroke(
                        boxPath,
                        with: .color(isSelected ? .accentColor : Self.furnitureStrokeColor),
                        lineWidth: isSelected ? 2.0 : 1.0
                    )
                }

                if let image = pieceImages[piece.id], w > 4.0, d > 4.0 {
                    let imageSize = image.size
                    let inner = rect.insetBy(dx: min(1.5, w / 6.0), dy: min(1.5, d / 6.0))
                    let ratio = imageSize.width > 0 && imageSize.height > 0
                        ? min(inner.width / imageSize.width, inner.height / imageSize.height) : 0
                    if ratio > 0 {
                        let fitted = CGSize(width: imageSize.width * ratio, height: imageSize.height * ratio)
                        var iconLayer = layer
                        if piece.modelMirrored { iconLayer.scaleBy(x: -1, y: 1) }
                        iconLayer.draw(
                            iconLayer.resolve(Image(nsImage: image)),
                            in: CGRect(x: -fitted.width / 2, y: -fitted.height / 2,
                                       width: fitted.width, height: fitted.height)
                        )
                    }
                    if isSelected {
                        layer.stroke(boxPath, with: .color(.accentColor), lineWidth: 2.0)
                    }
                } else if w > 40.0, let name = piece.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    let clipRect = rect.insetBy(dx: min(2.0, rect.width / 4.0), dy: min(1.0, rect.height / 4.0))
                    layer.clip(to: Path(clipRect))
                    let normAngle = piece.angle.truncatingRemainder(dividingBy: 2.0 * .pi)
                    let absAngle = abs(normAngle)
                    if absAngle > .pi / 2.0 && absAngle < 1.5 * .pi {
                        layer.rotate(by: Angle(radians: .pi))
                    }
                    let text = Text(name)
                        .font(.system(size: 10))
                        .foregroundStyle(Self.wallFillColor)
                    layer.draw(layer.resolve(text), at: .zero, anchor: .center)
                }
            }
        }
    }

    private func drawLabels(in context: inout GraphicsContext) {
        for label in scene.labels {
            let trimmed = label.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let worldPos = labelOverrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
            let pos = viewport.screenPoint(for: worldPos)
            let resolved = context.resolve(
                Text(trimmed)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.wallFillColor)
            )
            let size = resolved.measure(in: CGSize(width: 400, height: 200))
            if selection.contains(label.id) {
                let box = CGRect(
                    x: pos.x - size.width / 2.0 - 4.0,
                    y: pos.y - size.height / 2.0 - 2.0,
                    width: size.width + 8.0,
                    height: size.height + 4.0
                )
                context.stroke(Path(box), with: .color(.accentColor), lineWidth: 2.0)
            }
            context.draw(resolved, at: pos, anchor: .center)
        }
    }

    private func drawDimensionLines(in context: inout GraphicsContext) {
        for dim in scene.dimensionLines {
            let seg = dimensionOverrides[dim.id]
            drawSingleDimensionLine(
                start: seg?.start ?? dim.start,
                end: seg?.end ?? dim.end,
                offset: dim.offset,
                isSelected: selection.contains(dim.id),
                isPreview: false,
                in: &context
            )
        }
    }

    private func drawGroupSelectionFrames(in context: inout GraphicsContext) {
        for rawGroup in scene.groups where selection.contains(rawGroup.id) {
            let group = pieceOverrides[rawGroup.id]?.applied(to: rawGroup) ?? rawGroup
            let center = viewport.screenPoint(for: PlanPoint(x: group.x, y: group.y))
            let w = group.width * viewport.scale
            let d = group.depth * viewport.scale
            let rect = CGRect(x: -w / 2.0, y: -d / 2.0, width: w, height: d)
            context.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.rotate(by: Angle(radians: group.angle))
                layer.stroke(
                    Path(rect),
                    with: .color(.accentColor),
                    style: StrokeStyle(lineWidth: 2.0, dash: [6, 4])
                )
            }
        }
    }

    private func drawHoverOutline(outlines: [String: [PlanPoint]], in context: inout GraphicsContext) {
        guard toolMode == .select,
              let hoveredId = hoveredElementId,
              !selection.contains(hoveredId) else {
            return
        }
        let hoverColor = Color.accentColor.opacity(0.65)

        if let rawPiece = scene.pieces.first(where: { $0.id == hoveredId }) {
            let piece = pieceOverrides[hoveredId]?.applied(to: rawPiece) ?? rawPiece
            let center = viewport.screenPoint(for: PlanPoint(x: piece.x, y: piece.y))
            let w = piece.width * viewport.scale
            let d = piece.depth * viewport.scale
            let rect = CGRect(x: -w / 2.0, y: -d / 2.0, width: w, height: d)
            context.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.rotate(by: Angle(radians: piece.angle))
                layer.stroke(Path(rect), with: .color(hoverColor), lineWidth: 1.25)
            }
        } else if let rawGroup = scene.group(id: hoveredId) {
            let group = pieceOverrides[hoveredId]?.applied(to: rawGroup) ?? rawGroup
            let center = viewport.screenPoint(for: PlanPoint(x: group.x, y: group.y))
            let w = group.width * viewport.scale
            let d = group.depth * viewport.scale
            let rect = CGRect(x: -w / 2.0, y: -d / 2.0, width: w, height: d)
            context.drawLayer { layer in
                layer.translateBy(x: center.x, y: center.y)
                layer.rotate(by: Angle(radians: group.angle))
                layer.stroke(
                    Path(rect),
                    with: .color(hoverColor),
                    style: StrokeStyle(lineWidth: 1.25, dash: [5, 3])
                )
            }
        } else if scene.walls.contains(where: { $0.id == hoveredId }),
                  let outline = outlines[hoveredId], outline.count >= 3 {
            var path = Path()
            path.move(to: viewport.screenPoint(for: outline[0]))
            for p in outline.dropFirst() {
                path.addLine(to: viewport.screenPoint(for: p))
            }
            path.closeSubpath()
            context.stroke(path, with: .color(hoverColor), lineWidth: 1.25)
        } else if let room = scene.rooms.first(where: { $0.id == hoveredId }) {
            let pts = roomOverrides[room.id] ?? room.points
            guard pts.count >= 3 else { return }
            var path = Path()
            path.move(to: viewport.screenPoint(for: pts[0]))
            for p in pts.dropFirst() {
                path.addLine(to: viewport.screenPoint(for: p))
            }
            path.closeSubpath()
            context.stroke(path, with: .color(hoverColor), lineWidth: 1.25)
        } else if let label = scene.labels.first(where: { $0.id == hoveredId }) {
            let trimmed = label.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let worldPos = labelOverrides[label.id] ?? PlanPoint(x: label.x, y: label.y)
            let pos = viewport.screenPoint(for: worldPos)
            let resolved = context.resolve(
                Text(trimmed)
                    .font(.system(size: 12))
                    .foregroundStyle(Self.wallFillColor)
            )
            let size = resolved.measure(in: CGSize(width: 400, height: 200))
            let box = CGRect(
                x: pos.x - size.width / 2.0 - 4.0,
                y: pos.y - size.height / 2.0 - 2.0,
                width: size.width + 8.0,
                height: size.height + 4.0
            )
            context.stroke(Path(box), with: .color(hoverColor), lineWidth: 1.25)
        } else if let dim = scene.dimensionLines.first(where: { $0.id == hoveredId }) {
            let seg = dimensionOverrides[dim.id]
            let start = seg?.start ?? dim.start
            let end = seg?.end ?? dim.end
            let dx = end.x - start.x
            let dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length > 1e-6 else { return }
            let nx = -dy / length
            let ny = dx / length
            let p1 = viewport.screenPoint(for: PlanPoint(x: start.x + dim.offset * nx, y: start.y + dim.offset * ny))
            let p2 = viewport.screenPoint(for: PlanPoint(x: end.x + dim.offset * nx, y: end.y + dim.offset * ny))
            var path = Path()
            path.move(to: p1)
            path.addLine(to: p2)
            context.stroke(path, with: .color(hoverColor), lineWidth: 2.0)
        }
    }

    private func drawMarqueeSelection(in context: inout GraphicsContext) {
        guard let worldRect = overlayPreview.marqueeRect else { return }
        let p0 = viewport.screenPoint(for: PlanPoint(x: Double(worldRect.minX), y: Double(worldRect.minY)))
        let p1 = viewport.screenPoint(for: PlanPoint(x: Double(worldRect.maxX), y: Double(worldRect.maxY)))
        let screenRect = CGRect(
            x: min(p0.x, p1.x),
            y: min(p0.y, p1.y),
            width: abs(p1.x - p0.x),
            height: abs(p1.y - p0.y)
        )
        let path = Path(screenRect)
        context.fill(path, with: .color(Color.accentColor.opacity(0.10)))
        context.stroke(
            path,
            with: .color(.accentColor),
            style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])
        )
    }

    private func drawSingleDimensionLine(
        start: PlanPoint,
        end: PlanPoint,
        offset: Double,
        isSelected: Bool,
        isPreview: Bool,
        in context: inout GraphicsContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 1e-6 else { return }

        let nx = -dy / length
        let ny = dx / length
        let p1World = PlanPoint(x: start.x + offset * nx, y: start.y + offset * ny)
        let p2World = PlanPoint(x: end.x + offset * nx, y: end.y + offset * ny)

        let s0 = viewport.screenPoint(for: start)
        let e0 = viewport.screenPoint(for: end)
        let p1 = viewport.screenPoint(for: p1World)
        let p2 = viewport.screenPoint(for: p2World)

        let color: Color = (isSelected || isPreview) ? .accentColor : Self.wallFillColor
        let lineWidth: Double = (isSelected || isPreview) ? 2.0 : 1.0

        if abs(offset) > 0.5 {
            var ext = Path()
            ext.move(to: s0)
            ext.addLine(to: p1)
            ext.move(to: e0)
            ext.addLine(to: p2)
            context.stroke(ext, with: .color(color.opacity(0.45)), lineWidth: 0.75)
        }

        let tickHalf = 5.0
        var path = Path()
        path.move(to: p1)
        path.addLine(to: p2)
        path.move(to: CGPoint(x: p1.x - nx * tickHalf, y: p1.y - ny * tickHalf))
        path.addLine(to: CGPoint(x: p1.x + nx * tickHalf, y: p1.y + ny * tickHalf))
        path.move(to: CGPoint(x: p2.x - nx * tickHalf, y: p2.y - ny * tickHalf))
        path.addLine(to: CGPoint(x: p2.x + nx * tickHalf, y: p2.y + ny * tickHalf))
        context.stroke(path, with: .color(color), lineWidth: lineWidth)

        let mid = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
        drawDimensionPill(PlanFormatters.length(length, unit: lengthUnit), at: mid, color: color, in: &context)
    }

    private func drawOverlayPreview(in context: inout GraphicsContext) {
        // 1. Wall tool preview
        if !overlayPreview.wallChainPoints.isEmpty {
            let halfThickPx = max(2.0, overlayPreview.wallThickness * viewport.scale / 2.0)
            let pts = overlayPreview.wallChainPoints

            func drawWallStrip(from a: PlanPoint, to b: PlanPoint, dashed: Bool) {
                let sa = viewport.screenPoint(for: a)
                let sb = viewport.screenPoint(for: b)
                let dx = sb.x - sa.x
                let dy = sb.y - sa.y
                let len = hypot(dx, dy)
                guard len > 0.5 else { return }
                let nx = -dy / len * halfThickPx
                let ny = dx / len * halfThickPx
                var poly = Path()
                poly.move(to: CGPoint(x: sa.x + nx, y: sa.y + ny))
                poly.addLine(to: CGPoint(x: sb.x + nx, y: sb.y + ny))
                poly.addLine(to: CGPoint(x: sb.x - nx, y: sb.y - ny))
                poly.addLine(to: CGPoint(x: sa.x - nx, y: sa.y - ny))
                poly.closeSubpath()

                context.fill(poly, with: .color(Self.wallFillColor.opacity(dashed ? 0.35 : 0.65)))
                if dashed {
                    context.stroke(poly, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                } else {
                    context.stroke(poly, with: .color(.accentColor), lineWidth: 1.5)
                }
            }

            if pts.count >= 2 {
                for i in 0..<(pts.count - 1) {
                    drawWallStrip(from: pts[i], to: pts[i + 1], dashed: false)
                }
            }
            if let last = pts.last, let cursorEnd = overlayPreview.wallCursorEnd {
                drawWallStrip(from: last, to: cursorEnd, dashed: true)
            }

            for pt in pts {
                let sp = viewport.screenPoint(for: pt)
                let dot = Path(ellipseIn: CGRect(x: sp.x - 4, y: sp.y - 4, width: 8, height: 8))
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(.accentColor), lineWidth: 1.5)
            }
        }

        if let snapPt = overlayPreview.wallSnappedToEndpoint {
            let sp = viewport.screenPoint(for: snapPt)
            let ring = Path(ellipseIn: CGRect(x: sp.x - 7, y: sp.y - 7, width: 14, height: 14))
            context.stroke(ring, with: .color(.accentColor), lineWidth: 2.0)
        }

        // 2. Room tool preview
        if !overlayPreview.roomPoints.isEmpty {
            var all = overlayPreview.roomPoints
            if let cursor = overlayPreview.roomCursorPoint {
                all.append(cursor)
            }
            if all.count >= 2 {
                var path = Path()
                path.move(to: viewport.screenPoint(for: all[0]))
                for p in all.dropFirst() {
                    path.addLine(to: viewport.screenPoint(for: p))
                }
                if all.count >= 3 {
                    path.closeSubpath()
                    context.fill(path, with: .color(Color.accentColor.opacity(0.14)))
                }
                context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
            }
            for pt in overlayPreview.roomPoints {
                let sp = viewport.screenPoint(for: pt)
                let dot = Path(ellipseIn: CGRect(x: sp.x - 4, y: sp.y - 4, width: 8, height: 8))
                context.fill(dot, with: .color(.white))
                context.stroke(dot, with: .color(.accentColor), lineWidth: 1.5)
            }
        }

        // 3. Dimension tool preview
        if overlayPreview.dimensionStage != .idle,
           let start = overlayPreview.dimensionStart,
           let end = overlayPreview.dimensionEnd {
            let offset = overlayPreview.dimensionStage == .pickingOffset ? overlayPreview.dimensionOffset : 0.0
            drawSingleDimensionLine(
                start: start,
                end: end,
                offset: offset,
                isSelected: false,
                isPreview: true,
                in: &context
            )
        }
    }

    private func drawSnapGuides(in context: inout GraphicsContext) {
        for guide in overlayPreview.snapGuides {
            let p1 = viewport.screenPoint(for: guide.from)
            let p2 = viewport.screenPoint(for: guide.to)
            var path = Path()
            path.move(to: p1)
            path.addLine(to: p2)

            switch guide.kind {
            case .alignment:
                context.stroke(path, with: .color(Self.alignmentPinkColor), lineWidth: 1.0)
            case .wall:
                context.stroke(path, with: .color(.accentColor), lineWidth: 1.5)
            case .length, .angle:
                context.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
                if let label = guide.label, !label.isEmpty {
                    let mid = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
                    drawDimensionPill(label, at: mid, color: .accentColor, in: &context)
                }
            }
        }
    }

    private func drawSelectionHandles(in context: inout GraphicsContext) {
        guard let id = selection.first else { return }

        if let rawPiece = scene.pieces.first(where: { $0.id == id }) {
            let piece = pieceOverrides[id]?.applied(to: rawPiece) ?? rawPiece
            let handles = PlanGeometryMath.pieceHandlePositions(piece)

            // Top-left: rotation (circular handle with accent ring)
            drawCircularHandle(at: viewport.screenPoint(for: handles.rotate), fill: .white, stroke: .accentColor, in: &context)
            // Top-right: elevation (diamond / circle with inner dot)
            drawCircularHandle(at: viewport.screenPoint(for: handles.elevation), fill: .white, stroke: .accentColor, innerDot: true, in: &context)
            // Bottom-left: height (diamond / circle)
            drawDiamondHandle(at: viewport.screenPoint(for: handles.height), fill: .white, stroke: .accentColor, in: &context)
            // Bottom-right: width/depth resize (square handle)
            drawSquareHandle(at: viewport.screenPoint(for: handles.resize), fill: .white, stroke: .accentColor, in: &context)
        } else if let rawGroup = scene.group(id: id) {
            let group = pieceOverrides[id]?.applied(to: rawGroup) ?? rawGroup
            let handles = PlanGeometryMath.groupHandlePositions(group)

            drawCircularHandle(at: viewport.screenPoint(for: handles.rotate), fill: .white, stroke: .accentColor, in: &context)
            drawCircularHandle(at: viewport.screenPoint(for: handles.elevation), fill: .white, stroke: .accentColor, innerDot: true, in: &context)
            drawDiamondHandle(at: viewport.screenPoint(for: handles.height), fill: .white, stroke: .accentColor, in: &context)
            drawSquareHandle(at: viewport.screenPoint(for: handles.resize), fill: .white, stroke: .accentColor, in: &context)
        } else if let wall = scene.walls.first(where: { $0.id == id }) {
            let ov = wallOverrides[id]
            let s = viewport.screenPoint(for: ov?.start ?? wall.start)
            let e = viewport.screenPoint(for: ov?.end ?? wall.end)
            drawSquareHandle(at: s, fill: .white, stroke: .accentColor, in: &context)
            drawSquareHandle(at: e, fill: .white, stroke: .accentColor, in: &context)
        } else if let room = scene.rooms.first(where: { $0.id == id }) {
            let pts = roomOverrides[id] ?? room.points
            for pt in pts {
                drawSquareHandle(at: viewport.screenPoint(for: pt), fill: .white, stroke: .accentColor, in: &context)
            }
        }
    }

    private func drawCircularHandle(
        at p: CGPoint,
        fill: Color,
        stroke: Color,
        innerDot: Bool = false,
        in context: inout GraphicsContext
    ) {
        let r = 4.5
        let circle = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        context.fill(circle, with: .color(fill))
        context.stroke(circle, with: .color(stroke), lineWidth: 1.5)
        if innerDot {
            let ir = 1.6
            let dot = Path(ellipseIn: CGRect(x: p.x - ir, y: p.y - ir, width: ir * 2, height: ir * 2))
            context.fill(dot, with: .color(stroke))
        }
    }

    private func drawSquareHandle(at p: CGPoint, fill: Color, stroke: Color, in context: inout GraphicsContext) {
        let half = 4.0
        let rect = Path(CGRect(x: p.x - half, y: p.y - half, width: half * 2, height: half * 2))
        context.fill(rect, with: .color(fill))
        context.stroke(rect, with: .color(stroke), lineWidth: 1.5)
    }

    private func drawDiamondHandle(at p: CGPoint, fill: Color, stroke: Color, in context: inout GraphicsContext) {
        let half = 5.0
        var path = Path()
        path.move(to: CGPoint(x: p.x, y: p.y - half))
        path.addLine(to: CGPoint(x: p.x + half, y: p.y))
        path.addLine(to: CGPoint(x: p.x, y: p.y + half))
        path.addLine(to: CGPoint(x: p.x - half, y: p.y))
        path.closeSubpath()
        context.fill(path, with: .color(fill))
        context.stroke(path, with: .color(stroke), lineWidth: 1.5)
    }

    private func drawDynamicDistances(_ distances: DynamicWallDistances, in context: inout GraphicsContext) {
        let color = Color.accentColor
        let hits = [distances.left, distances.right, distances.up, distances.down].compactMap { $0 }

        for hit in hits {
            let p1 = viewport.screenPoint(for: hit.from)
            let p2 = viewport.screenPoint(for: hit.to)
            let dx = p2.x - p1.x
            let dy = p2.y - p1.y
            let len = hypot(dx, dy)
            guard len > 1.0 else { continue }

            let nx = -dy / len
            let ny = dx / len
            let tick = 4.0

            var line = Path()
            line.move(to: p1)
            line.addLine(to: p2)
            context.stroke(
                line,
                with: .color(color),
                style: StrokeStyle(lineWidth: 1.0, dash: [4, 3])
            )

            var ticks = Path()
            ticks.move(to: CGPoint(x: p1.x - nx * tick, y: p1.y - ny * tick))
            ticks.addLine(to: CGPoint(x: p1.x + nx * tick, y: p1.y + ny * tick))
            ticks.move(to: CGPoint(x: p2.x - nx * tick, y: p2.y - ny * tick))
            ticks.addLine(to: CGPoint(x: p2.x + nx * tick, y: p2.y + ny * tick))
            context.stroke(ticks, with: .color(color), lineWidth: 1.0)

            let mid = CGPoint(x: (p1.x + p2.x) / 2.0, y: (p1.y + p2.y) / 2.0)
            drawDimensionPill(
                PlanFormatters.length(hit.distanceCm, unit: lengthUnit),
                at: mid,
                color: color,
                in: &context
            )
        }

        let coordText = "X : \(PlanFormatters.length(distances.center.x, unit: lengthUnit))  Y : \(PlanFormatters.length(distances.center.y, unit: lengthUnit))"
        let resolved = context.resolve(
            Text(coordText)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
        )
        let textSize = resolved.measure(in: CGSize(width: 400, height: 40))
        let pillRect = CGRect(x: 12, y: 12, width: textSize.width + 16, height: textSize.height + 8)
        context.fill(Path(roundedRect: pillRect, cornerRadius: 6), with: .color(color))
        context.draw(
            resolved,
            at: CGPoint(x: pillRect.midX, y: pillRect.midY),
            anchor: .center
        )
    }

    private func drawDimensionPill(
        _ label: String,
        at point: CGPoint,
        color: Color,
        in context: inout GraphicsContext
    ) {
        let resolved = context.resolve(
            Text(label)
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(color)
        )
        let size = resolved.measure(in: CGSize(width: 200, height: 40))
        let bg = CGRect(
            x: point.x - size.width / 2.0 - 4.0,
            y: point.y - size.height / 2.0 - 1.5,
            width: size.width + 8.0,
            height: size.height + 3.0
        )
        context.fill(Path(roundedRect: bg, cornerRadius: 3), with: .color(.white.opacity(0.9)))
        context.draw(resolved, at: point, anchor: .center)
    }

    private func drawValueBubble(_ bubble: PlanValueBubble, canvasSize: CGSize, in context: inout GraphicsContext) {
        let resolved = context.resolve(
            Text(bubble.text)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.white)
        )
        let textSize = resolved.measure(in: CGSize(width: 300, height: 60))
        let w = textSize.width + 14.0
        let h = textSize.height + 8.0
        var x = bubble.screenPoint.x + 14.0
        var y = bubble.screenPoint.y - h - 10.0
        x = min(max(8.0, x), max(8.0, canvasSize.width - w - 8.0))
        y = min(max(8.0, y), max(8.0, canvasSize.height - h - 8.0))
        let rect = CGRect(x: x, y: y, width: w, height: h)
        context.fill(Path(roundedRect: rect, cornerRadius: 6), with: .color(Color.black.opacity(0.82)))
        context.draw(resolved, at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
    }
}
#endif
