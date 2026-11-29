import Foundation

extension RoomDetection {
    internal static func roomPolygonImpl(at point: PlanPoint, walls: [WallGeometryInput]) -> [PlanPoint]? {
        guard point.x.isFinite, point.y.isFinite, !walls.isEmpty else {
            return nil
        }

        let outlinesById = WallGeometry.outlines(walls)
        var wallPolygons: [[PlanPoint]] = []
        wallPolygons.reserveCapacity(walls.count)

        for wall in walls {
            guard let pts = outlinesById[wall.id],
                  pts.count >= 3,
                  abs(Polygon2D.signedArea(pts)) > 1e-6 else {
                continue
            }
            if Polygon2D.contains(pts, point) || distanceToPolygonBoundary(pts, point) <= 1e-5 {
                return nil
            }
            wallPolygons.append(pts)
        }

        guard !wallPolygons.isEmpty else {
            return nil
        }

        var graph = PlanarFaceBuilder()
        for poly in wallPolygons {
            graph.addPolygon(poly)
        }

        let faces = graph.extractPositiveFaces()
        var bestArea: Double = .infinity
        var bestPoly: [PlanPoint]? = nil

        for face in faces {
            let area = Polygon2D.signedArea(face)
            guard area > 1e-4, area < bestArea else { continue }
            if Polygon2D.contains(face, point) {
                bestArea = area
                bestPoly = face
            }
        }

        guard let rawPoly = bestPoly else {
            return nil
        }

        var cleaned = removeDuplicatesAndCollinear(rawPoly, eps: 1e-4)
        guard cleaned.count >= 3 else {
            return nil
        }
        let signed = Polygon2D.signedArea(cleaned)
        guard abs(signed) > 1e-4 else {
            return nil
        }
        if signed < 0 {
            cleaned.reverse()
        }
        return cleaned
    }

    private static func distanceToPolygonBoundary(_ poly: [PlanPoint], _ p: PlanPoint) -> Double {
        var minDist = Double.infinity
        for i in 0..<poly.count {
            let a = poly[i]
            let b = poly[(i + 1) % poly.count]
            let d = pointToSegmentDistance(p, a, b)
            if d < minDist {
                minDist = d
            }
        }
        return minDist
    }

    private static func pointToSegmentDistance(_ p: PlanPoint, _ a: PlanPoint, _ b: PlanPoint) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq <= 1e-18 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0.0, min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    private static func removeDuplicatesAndCollinear(_ points: [PlanPoint], eps: Double) -> [PlanPoint] {
        var ring = points
        var changed = true
        while changed && ring.count >= 3 {
            changed = false

            var deduped: [PlanPoint] = []
            deduped.reserveCapacity(ring.count)
            for p in ring {
                if let last = deduped.last, hypot(p.x - last.x, p.y - last.y) <= eps {
                    changed = true
                    continue
                }
                deduped.append(p)
            }
            while deduped.count >= 2,
                  let first = deduped.first,
                  let last = deduped.last,
                  hypot(first.x - last.x, first.y - last.y) <= eps {
                deduped.removeLast()
                changed = true
            }
            ring = deduped
            guard ring.count >= 3 else { break }

            for i in 0..<ring.count {
                let a = ring[(i + ring.count - 1) % ring.count]
                let b = ring[i]
                let c = ring[(i + 1) % ring.count]
                let baseLen = hypot(c.x - a.x, c.y - a.y)
                if baseLen <= eps {
                    ring.remove(at: i)
                    changed = true
                    break
                }
                let cross = abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x))
                if cross / baseLen <= eps {
                    ring.remove(at: i)
                    changed = true
                    break
                }
            }
        }
        return ring
    }
}

private struct PlanarFaceBuilder {
    private struct GridKey: Hashable {
        let gx: Int
        let gy: Int
    }

    private struct Segment {
        let a: PlanPoint
        let b: PlanPoint
        let minX: Double
        let maxX: Double
        let minY: Double
        let maxY: Double

        init(_ a: PlanPoint, _ b: PlanPoint) {
            self.a = a
            self.b = b
            self.minX = min(a.x, b.x)
            self.maxX = max(a.x, b.x)
            self.minY = min(a.y, b.y)
            self.maxY = max(a.y, b.y)
        }
    }

    private struct EdgeKey: Hashable {
        let u: Int
        let v: Int
        init(_ a: Int, _ b: Int) {
            if a < b {
                u = a; v = b
            } else {
                u = b; v = a
            }
        }
    }

    private let snapEps: Double = 1e-4
    private let gridSize: Double = 1.0
    private var vertices: [PlanPoint] = []
    private var grid: [GridKey: [Int]] = [:]
    private var segments: [Segment] = []

    private mutating func intern(_ p: PlanPoint) -> Int {
        let gx = Int(floor(p.x / gridSize))
        let gy = Int(floor(p.y / gridSize))
        var bestIdx: Int?
        var bestDist = snapEps

        for dx in -1...1 {
            for dy in -1...1 {
                guard let bucket = grid[GridKey(gx: gx + dx, gy: gy + dy)] else { continue }
                for idx in bucket {
                    let q = vertices[idx]
                    let d = hypot(p.x - q.x, p.y - q.y)
                    if d <= bestDist {
                        bestDist = d
                        bestIdx = idx
                    }
                }
            }
        }

        if let idx = bestIdx {
            return idx
        }
        let idx = vertices.count
        vertices.append(p)
        grid[GridKey(gx: gx, gy: gy), default: []].append(idx)
        return idx
    }

    mutating func addPolygon(_ poly: [PlanPoint]) {
        guard poly.count >= 3 else { return }
        let indices = poly.map { intern($0) }
        for i in 0..<indices.count {
            let u = indices[i]
            let v = indices[(i + 1) % indices.count]
            if u != v {
                segments.append(Segment(vertices[u], vertices[v]))
            }
        }
    }

    mutating func extractPositiveFaces() -> [[PlanPoint]] {
        let n = segments.count
        guard n >= 3 else { return [] }

        var splits: [[Double]] = Array(repeating: [0.0, 1.0], count: n)
        let tol = snapEps

        for i in 0..<n {
            let s1 = segments[i]
            let dx1 = s1.b.x - s1.a.x
            let dy1 = s1.b.y - s1.a.y
            let len1 = hypot(dx1, dy1)
            guard len1 > tol else { continue }
            let tEps = tol / len1

            for j in (i + 1)..<n {
                let s2 = segments[j]
                if s1.maxX + tol < s2.minX || s2.maxX + tol < s1.minX ||
                   s1.maxY + tol < s2.minY || s2.maxY + tol < s1.minY {
                    continue
                }

                let dx2 = s2.b.x - s2.a.x
                let dy2 = s2.b.y - s2.a.y
                let len2 = hypot(dx2, dy2)
                guard len2 > tol else { continue }
                let uEps = tol / len2

                let denom = dx1 * dy2 - dy1 * dx2
                if abs(denom) > 1e-8 * len1 * len2 {
                    let rx = s2.a.x - s1.a.x
                    let ry = s2.a.y - s1.a.y
                    let t = (rx * dy2 - ry * dx2) / denom
                    let u = (rx * dy1 - ry * dx1) / denom
                    if t >= -tEps && t <= 1.0 + tEps && u >= -uEps && u <= 1.0 + uEps {
                        if t > tEps && t < 1.0 - tEps {
                            splits[i].append(t)
                        }
                        if u > uEps && u < 1.0 - uEps {
                            splits[j].append(u)
                        }
                    }
                }

                // Endpoint-on-segment checks (handles collinear overlaps and near-parallel touches)
                if abs(denom) <= 1e-4 * len1 * len2 {
                    let len1Sq = len1 * len1
                    let len2Sq = len2 * len2
                    for pt in [s2.a, s2.b] {
                        let perp = abs((pt.x - s1.a.x) * dy1 - (pt.y - s1.a.y) * dx1) / len1
                        if perp <= tol {
                            let t = ((pt.x - s1.a.x) * dx1 + (pt.y - s1.a.y) * dy1) / len1Sq
                            if t > tEps && t < 1.0 - tEps {
                                splits[i].append(t)
                            }
                        }
                    }
                    for pt in [s1.a, s1.b] {
                        let perp = abs((pt.x - s2.a.x) * dy2 - (pt.y - s2.a.y) * dx2) / len2
                        if perp <= tol {
                            let u = ((pt.x - s2.a.x) * dx2 + (pt.y - s2.a.y) * dy2) / len2Sq
                            if u > uEps && u < 1.0 - uEps {
                                splits[j].append(u)
                            }
                        }
                    }
                }
            }
        }

        var edgeSet = Set<EdgeKey>()
        for i in 0..<n {
            let s = segments[i]
            let ts = splits[i].sorted()
            var prevVertex = intern(s.a)
            for k in 1..<ts.count {
                let t = ts[k]
                let pt = (k == ts.count - 1)
                    ? s.b
                    : PlanPoint(s.a.x + t * (s.b.x - s.a.x), s.a.y + t * (s.b.y - s.a.y))
                let nextVertex = intern(pt)
                if nextVertex != prevVertex {
                    edgeSet.insert(EdgeKey(prevVertex, nextVertex))
                    prevVertex = nextVertex
                }
            }
        }

        let undirectedEdges = Array(edgeSet)
        let heCount = undirectedEdges.count * 2
        guard heCount >= 6 else { return [] }

        var origins = [Int](repeating: 0, count: heCount)
        var dests = [Int](repeating: 0, count: heCount)
        var outgoing: [[Int]] = Array(repeating: [], count: vertices.count)

        for (eIdx, edge) in undirectedEdges.enumerated() {
            let h0 = eIdx * 2
            let h1 = h0 + 1
            origins[h0] = edge.u; dests[h0] = edge.v
            origins[h1] = edge.v; dests[h1] = edge.u
            outgoing[edge.u].append(h0)
            outgoing[edge.v].append(h1)
        }

        var posInOutgoing = [Int](repeating: 0, count: heCount)
        for v in 0..<vertices.count {
            let originPt = vertices[v]
            outgoing[v].sort { a, b in
                let pa = vertices[dests[a]]
                let pb = vertices[dests[b]]
                return atan2(pa.y - originPt.y, pa.x - originPt.x) < atan2(pb.y - originPt.y, pb.x - originPt.x)
            }
            for (pos, he) in outgoing[v].enumerated() {
                posInOutgoing[he] = pos
            }
        }

        var nextHe = [Int](repeating: -1, count: heCount)
        for he in 0..<heCount {
            let v = dests[he]
            let twin = he ^ 1
            let adj = outgoing[v]
            let deg = adj.count
            let pos = posInOutgoing[twin]
            nextHe[he] = adj[(pos - 1 + deg) % deg]
        }

        var visited = [Bool](repeating: false, count: heCount)
        var result: [[PlanPoint]] = []

        for startHe in 0..<heCount where !visited[startHe] {
            var poly: [PlanPoint] = []
            var curr = startHe
            var steps = 0
            var closed = false

            while steps <= heCount {
                if visited[curr] {
                    closed = (curr == startHe)
                    break
                }
                visited[curr] = true
                poly.append(vertices[origins[curr]])
                curr = nextHe[curr]
                steps += 1
                if curr == startHe {
                    closed = true
                    break
                }
            }

            if closed, poly.count >= 3, Polygon2D.signedArea(poly) > 1e-4 {
                result.append(poly)
            }
        }

        return result
    }
}
