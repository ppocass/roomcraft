import Foundation

extension Polygon2D {
    internal static func signedAreaImpl(_ points: [PlanPoint]) -> Double {
        guard points.count >= 3 else { return 0.0 }
        var sum = 0.0
        var j = points.count - 1
        for i in 0..<points.count {
            sum += points[j].x * points[i].y - points[i].x * points[j].y
            j = i
        }
        return 0.5 * sum
    }

    internal static func containsImpl(_ points: [PlanPoint], _ p: PlanPoint) -> Bool {
        guard points.count >= 3 else { return false }
        var inside = false
        var j = points.count - 1
        for i in 0..<points.count {
            let xi = points[i].x
            let yi = points[i].y
            let xj = points[j].x
            let yj = points[j].y
            if (yi > p.y) != (yj > p.y) {
                let intersectX = (xj - xi) * (p.y - yi) / (yj - yi) + xi
                if p.x < intersectX {
                    inside.toggle()
                }
            }
            j = i
        }
        return inside
    }

    internal static func cleanedRing(_ points: [PlanPoint]) -> [Int] {
        guard points.count >= 3 else { return [] }
        let eps = 1e-9
        var ring = Array(points.indices)

        var changed = true
        while changed {
            changed = false

            // Remove consecutive duplicate points
            var deduped: [Int] = []
            deduped.reserveCapacity(ring.count)
            for idx in ring {
                if let last = deduped.last {
                    let a = points[last]
                    let b = points[idx]
                    if hypot(a.x - b.x, a.y - b.y) <= eps {
                        changed = true
                        continue
                    }
                }
                deduped.append(idx)
            }
            while deduped.count >= 2 {
                let first = points[deduped[0]]
                let last = points[deduped[deduped.count - 1]]
                if hypot(first.x - last.x, first.y - last.y) <= eps {
                    deduped.removeLast()
                    changed = true
                } else {
                    break
                }
            }
            ring = deduped
            guard ring.count >= 3 else { return [] }

            // Remove one collinear consecutive vertex per pass
            for i in 0..<ring.count {
                let prev = ring[(i + ring.count - 1) % ring.count]
                let curr = ring[i]
                let next = ring[(i + 1) % ring.count]
                let a = points[prev]
                let b = points[curr]
                let c = points[next]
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
            guard ring.count >= 3 else { return [] }
        }

        let area = signedAreaImpl(ring.map { points[$0] })
        guard abs(area) > 1e-9 else { return [] }
        return ring
    }

    internal static func triangulateImpl(_ points: [PlanPoint]) -> [Int] {
        var ring = cleanedRing(points)
        guard ring.count >= 3 else { return [] }

        let area = signedAreaImpl(ring.map { points[$0] })
        guard abs(area) > 1e-9 else { return [] }
        let windingSign = area > 0 ? 1.0 : -1.0

        var triangles: [Int] = []
        triangles.reserveCapacity((ring.count - 2) * 3)

        while ring.count > 3 {
            var clipped = false

            // Primary pass: strictly convex ears with no other vertices inside or on edges
            for i in 0..<ring.count {
                let prev = ring[(i + ring.count - 1) % ring.count]
                let curr = ring[i]
                let next = ring[(i + 1) % ring.count]
                let a = points[prev]
                let b = points[curr]
                let c = points[next]

                if cross2D(a, b, c) * windingSign <= 1e-12 {
                    continue
                }

                if !containsAnyRingVertex(ring: ring, skip: (prev, curr, next), a: a, b: b, c: c, points: points, windingSign: windingSign, eps: -1e-11) {
                    triangles.append(prev)
                    triangles.append(curr)
                    triangles.append(next)
                    ring.remove(at: i)
                    clipped = true
                    break
                }
            }

            if !clipped {
                // Fallback pass: allow nearly-collinear vertices created during clipping
                for i in 0..<ring.count {
                    let prev = ring[(i + ring.count - 1) % ring.count]
                    let curr = ring[i]
                    let next = ring[(i + 1) % ring.count]
                    let a = points[prev]
                    let b = points[curr]
                    let c = points[next]

                    let signedCross = cross2D(a, b, c) * windingSign
                    if signedCross < -1e-9 {
                        continue
                    }

                    if !containsAnyRingVertex(ring: ring, skip: (prev, curr, next), a: a, b: b, c: c, points: points, windingSign: windingSign, eps: 1e-11) {
                        if signedCross > 1e-12 {
                            triangles.append(prev)
                            triangles.append(curr)
                            triangles.append(next)
                        }
                        ring.remove(at: i)
                        clipped = true
                        break
                    }
                }
            }

            if !clipped {
                return []
            }
        }

        if ring.count == 3 {
            let a = ring[0]
            let b = ring[1]
            let c = ring[2]
            if cross2D(points[a], points[b], points[c]) * windingSign > 1e-12 {
                triangles.append(a)
                triangles.append(b)
                triangles.append(c)
            }
        }

        return triangles
    }

    private static func cross2D(_ a: PlanPoint, _ b: PlanPoint, _ c: PlanPoint) -> Double {
        (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
    }

    private static func containsAnyRingVertex(
        ring: [Int],
        skip: (Int, Int, Int),
        a: PlanPoint,
        b: PlanPoint,
        c: PlanPoint,
        points: [PlanPoint],
        windingSign: Double,
        eps: Double
    ) -> Bool {
        for idx in ring {
            if idx == skip.0 || idx == skip.1 || idx == skip.2 {
                continue
            }
            let p = points[idx]
            let c1 = cross2D(a, b, p) * windingSign
            let c2 = cross2D(b, c, p) * windingSign
            let c3 = cross2D(c, a, p) * windingSign
            if c1 >= eps && c2 >= eps && c3 >= eps {
                return true
            }
        }
        return false
    }
}
