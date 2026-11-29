#if os(macOS)
import SwiftUI
import RoomcraftCore

struct PlanCanvasView: View {
    let scene: LevelSceneData
    let viewport: PlanViewport
    let selection: Set<String>
    let pieceOverrides: [String: PlanPoint]
    let dynamicDistances: DynamicWallDistances?

    private static let gridMinorColor = Color(red: 0xEE / 255.0, green: 0xEE / 255.0, blue: 0xEE / 255.0)
    private static let gridMajorColor = Color(red: 0xDD / 255.0, green: 0xDD / 255.0, blue: 0xDD / 255.0)
    private static let roomFillColor = Color(red: 0xF3 / 255.0, green: 0xEF / 255.0, blue: 0xE6 / 255.0)
    private static let wallFillColor = Color(red: 0x3A / 255.0, green: 0x3A / 255.0, blue: 0x3A / 255.0)
    private static let furnitureFillColor = Color(red: 0xE8 / 255.0, green: 0xE2 / 255.0, blue: 0xD6 / 255.0)
    private static let furnitureStrokeColor = Color(red: 0x8A / 255.0, green: 0x7F / 255.0, blue: 0x6E / 255.0)

    var body: some View {
        Canvas { context, size in
            drawBackground(in: &context, size: size)
            drawGrid(in: &context, size: size)
            drawRooms(in: &context)
            drawWalls(in: &context)
            drawPieces(in: &context)
            drawLabels(in: &context)
            drawDimensionLines(in: &context)
            if let dynamicDistances {
                drawDynamicDistances(dynamicDistances, in: &context)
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
        for room in scene.rooms where room.points.count >= 3 {
            var path = Path()
            let first = viewport.screenPoint(for: room.points[0])
            path.move(to: first)
            for p in room.points.dropFirst() {
                path.addLine(to: viewport.screenPoint(for: p))
            }
            path.closeSubpath()

            context.fill(path, with: .color(Self.roomFillColor))

            if selection.contains(room.id) {
                context.stroke(path, with: .color(.accentColor), lineWidth: 2.0)
            }

            if let centroid = PlanGeometryMath.centroid(of: room.points) {
                let center = viewport.screenPoint(for: centroid)
                let areaText = PlanFormatters.areaM2(Polygon2D.area(room.points))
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

    private func drawWalls(in context: inout GraphicsContext) {
        for wall in scene.walls {
            guard let outline = scene.wallOutlines[wall.id], outline.count >= 3 else { continue }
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
        // Draw doors/windows first, then furniture on top (matches hit-test order)
        for piece in scene.pieces where piece.kind == .doorOrWindow {
            drawSinglePiece(piece, in: &context)
        }
        for piece in scene.pieces where piece.kind != .doorOrWindow {
            drawSinglePiece(piece, in: &context)
        }
    }

    private func drawSinglePiece(_ rawPiece: HomePiece, in context: inout GraphicsContext) {
        var piece = rawPiece
        if let overridePos = pieceOverrides[piece.id] {
            piece.x = overridePos.x
            piece.y = overridePos.y
        }

        let center = viewport.screenPoint(for: PlanPoint(x: piece.x, y: piece.y))
        let w = piece.width * viewport.scale
        let d = piece.depth * viewport.scale
        let rect = CGRect(x: -w / 2.0, y: -d / 2.0, width: w, height: d)
        let isSelected = selection.contains(piece.id)

        context.drawLayer { layer in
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

                // Quarter-circle opening arc with radius = width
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
                layer.stroke(
                    boxPath,
                    with: .color(isSelected ? .accentColor : Self.furnitureStrokeColor),
                    lineWidth: isSelected ? 2.0 : 1.0
                )

                if w > 40.0, let name = piece.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                    let clipRect = rect.insetBy(dx: min(2.0, rect.width / 4.0), dy: min(1.0, rect.height / 4.0))
                    layer.clip(to: Path(clipRect))
                    // Flip text upright if rotated upside-down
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
            let pos = viewport.screenPoint(for: PlanPoint(x: label.x, y: label.y))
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
            let dx = dim.end.x - dim.start.x
            let dy = dim.end.y - dim.start.y
            let length = hypot(dx, dy)
            guard length > 1e-6 else { continue }

            let nx = -dy / length
            let ny = dx / length
            let p1World = PlanPoint(x: dim.start.x + dim.offset * nx, y: dim.start.y + dim.offset * ny)
            let p2World = PlanPoint(x: dim.end.x + dim.offset * nx, y: dim.end.y + dim.offset * ny)

            let s0 = viewport.screenPoint(for: dim.start)
            let e0 = viewport.screenPoint(for: dim.end)
            let p1 = viewport.screenPoint(for: p1World)
            let p2 = viewport.screenPoint(for: p2World)

            let isSelected = selection.contains(dim.id)
            let color: Color = isSelected ? .accentColor : Self.wallFillColor
            let lineWidth: Double = isSelected ? 2.0 : 1.0

            // Extension lines from start/end to offset line
            if abs(dim.offset) > 0.5 {
                var ext = Path()
                ext.move(to: s0)
                ext.addLine(to: p1)
                ext.move(to: e0)
                ext.addLine(to: p2)
                context.stroke(ext, with: .color(color.opacity(0.4)), lineWidth: 0.75)
            }

            // Main dimension line + end ticks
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
            drawDimensionPill(PlanFormatters.cm(length), at: mid, color: color, in: &context)
        }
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
                PlanFormatters.cm(hit.distanceCm, decimalsIfNeeded: true),
                at: mid,
                color: color,
                in: &context
            )
        }

        // Center coordinates pill at top-left of canvas
        let coordText = "X : \(PlanFormatters.cm(distances.center.x, decimalsIfNeeded: true))  Y : \(PlanFormatters.cm(distances.center.y, decimalsIfNeeded: true))"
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
}
#endif
