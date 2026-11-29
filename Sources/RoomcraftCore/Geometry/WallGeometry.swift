import Foundation

extension WallGeometry {
    internal static func outlinesImpl(_ walls: [WallGeometryInput]) -> [String: [PlanPoint]] {
        var byId: [String: WallGeometryInput] = [:]
        byId.reserveCapacity(walls.count)
        for wall in walls {
            byId[wall.id] = wall
        }

        var unjoinedCache: [String: [PlanPoint]] = [:]
        unjoinedCache.reserveCapacity(walls.count)
        for wall in walls {
            unjoinedCache[wall.id] = unjoinedShapePoints(wall)
        }

        var outlinesCache: [String: [PlanPoint]] = [:]
        outlinesCache.reserveCapacity(walls.count)

        let epsilon = 0.01

        for wall in walls {
            guard var wallPoints = unjoinedCache[wall.id], wallPoints.count >= 4 else {
                outlinesCache[wall.id] = []
                continue
            }

            let leftSideStartPointIndex = 0
            let rightSideStartPointIndex = wallPoints.count - 1
            let leftSideEndPointIndex = wallPoints.count / 2 - 1
            let rightSideEndPointIndex = wallPoints.count / 2

            if let startId = wall.wallAtStart,
               let wallAtStart = byId[startId],
               let wallAtStartPoints = unjoinedCache[startId],
               wallAtStartPoints.count >= 4 {
                let wallAtStartLeftSideStartPointIndex = 0
                let wallAtStartRightSideStartPointIndex = wallAtStartPoints.count - 1
                let wallAtStartLeftSideEndPointIndex = wallAtStartPoints.count / 2 - 1
                let wallAtStartRightSideEndPointIndex = wallAtStartPoints.count / 2

                let wallAtStartJoinedAtEnd = wallAtStart.wallAtEnd == wall.id
                    && (wallAtStart.wallAtStart != wall.id
                        || (wallAtStart.end.x == wall.start.x && wallAtStart.end.y == wall.start.y))
                let wallAtStartJoinedAtStart = wallAtStart.wallAtStart == wall.id
                    && (wallAtStart.wallAtEnd != wall.id
                        || (wallAtStart.start.x == wall.start.x && wallAtStart.start.y == wall.start.y))

                let cachedStartPoints = outlinesCache[startId]
                let limit = 2.0 * max(wall.thickness, wallAtStart.thickness)

                if wallAtStartJoinedAtEnd {
                    wallPoints[leftSideStartPointIndex] = computeIntersection(
                        wallPoints[leftSideStartPointIndex],
                        wallPoints[leftSideStartPointIndex + 1],
                        wallAtStartPoints[wallAtStartLeftSideEndPointIndex],
                        wallAtStartPoints[wallAtStartLeftSideEndPointIndex - 1],
                        limit: limit
                    )
                    wallPoints[rightSideStartPointIndex] = computeIntersection(
                        wallPoints[rightSideStartPointIndex],
                        wallPoints[rightSideStartPointIndex - 1],
                        wallAtStartPoints[wallAtStartRightSideEndPointIndex],
                        wallAtStartPoints[wallAtStartRightSideEndPointIndex + 1],
                        limit: limit
                    )

                    if let cached = cachedStartPoints {
                        if abs(wallPoints[leftSideStartPointIndex].x - cached[wallAtStartLeftSideEndPointIndex].x) < epsilon
                            && abs(wallPoints[leftSideStartPointIndex].y - cached[wallAtStartLeftSideEndPointIndex].y) < epsilon {
                            wallPoints[leftSideStartPointIndex] = cached[wallAtStartLeftSideEndPointIndex]
                        }
                        if abs(wallPoints[rightSideStartPointIndex].x - cached[wallAtStartRightSideEndPointIndex].x) < epsilon
                            && abs(wallPoints[rightSideStartPointIndex].y - cached[wallAtStartRightSideEndPointIndex].y) < epsilon {
                            wallPoints[rightSideStartPointIndex] = cached[wallAtStartRightSideEndPointIndex]
                        }
                    }
                } else if wallAtStartJoinedAtStart {
                    wallPoints[leftSideStartPointIndex] = computeIntersection(
                        wallPoints[leftSideStartPointIndex],
                        wallPoints[leftSideStartPointIndex + 1],
                        wallAtStartPoints[wallAtStartRightSideStartPointIndex],
                        wallAtStartPoints[wallAtStartRightSideStartPointIndex - 1],
                        limit: limit
                    )
                    wallPoints[rightSideStartPointIndex] = computeIntersection(
                        wallPoints[rightSideStartPointIndex],
                        wallPoints[rightSideStartPointIndex - 1],
                        wallAtStartPoints[wallAtStartLeftSideStartPointIndex],
                        wallAtStartPoints[wallAtStartLeftSideStartPointIndex + 1],
                        limit: limit
                    )

                    if let cached = cachedStartPoints {
                        if abs(wallPoints[leftSideStartPointIndex].x - cached[wallAtStartRightSideStartPointIndex].x) < epsilon
                            && abs(wallPoints[leftSideStartPointIndex].y - cached[wallAtStartRightSideStartPointIndex].y) < epsilon {
                            wallPoints[leftSideStartPointIndex] = cached[wallAtStartRightSideStartPointIndex]
                        }
                        if abs(wallPoints[rightSideStartPointIndex].x - cached[wallAtStartLeftSideStartPointIndex].x) < epsilon
                            && abs(wallPoints[rightSideStartPointIndex].y - cached[wallAtStartLeftSideStartPointIndex].y) < epsilon {
                            wallPoints[rightSideStartPointIndex] = cached[wallAtStartLeftSideStartPointIndex]
                        }
                    }
                }
            }

            if let endId = wall.wallAtEnd,
               let wallAtEnd = byId[endId],
               let wallAtEndPoints = unjoinedCache[endId],
               wallAtEndPoints.count >= 4 {
                let wallAtEndLeftSideStartPointIndex = 0
                let wallAtEndRightSideStartPointIndex = wallAtEndPoints.count - 1
                let wallAtEndLeftSideEndPointIndex = wallAtEndPoints.count / 2 - 1
                let wallAtEndRightSideEndPointIndex = wallAtEndPoints.count / 2

                let wallAtEndJoinedAtStart = wallAtEnd.wallAtStart == wall.id
                    && (wallAtEnd.wallAtEnd != wall.id
                        || (wallAtEnd.start.x == wall.end.x && wallAtEnd.start.y == wall.end.y))
                let wallAtEndJoinedAtEnd = wallAtEnd.wallAtEnd == wall.id
                    && (wallAtEnd.wallAtStart != wall.id
                        || (wallAtEnd.end.x == wall.end.x && wallAtEnd.end.y == wall.end.y))

                let cachedEndPoints = outlinesCache[endId]
                let limit = 2.0 * max(wall.thickness, wallAtEnd.thickness)

                if wallAtEndJoinedAtStart {
                    wallPoints[leftSideEndPointIndex] = computeIntersection(
                        wallPoints[leftSideEndPointIndex],
                        wallPoints[leftSideEndPointIndex - 1],
                        wallAtEndPoints[wallAtEndLeftSideStartPointIndex],
                        wallAtEndPoints[wallAtEndLeftSideStartPointIndex + 1],
                        limit: limit
                    )
                    wallPoints[rightSideEndPointIndex] = computeIntersection(
                        wallPoints[rightSideEndPointIndex],
                        wallPoints[rightSideEndPointIndex + 1],
                        wallAtEndPoints[wallAtEndRightSideStartPointIndex],
                        wallAtEndPoints[wallAtEndRightSideStartPointIndex - 1],
                        limit: limit
                    )

                    if let cached = cachedEndPoints {
                        if abs(wallPoints[leftSideEndPointIndex].x - cached[wallAtEndLeftSideStartPointIndex].x) < epsilon
                            && abs(wallPoints[leftSideEndPointIndex].y - cached[wallAtEndLeftSideStartPointIndex].y) < epsilon {
                            wallPoints[leftSideEndPointIndex] = cached[wallAtEndLeftSideStartPointIndex]
                        }
                        if abs(wallPoints[rightSideEndPointIndex].x - cached[wallAtEndRightSideStartPointIndex].x) < epsilon
                            && abs(wallPoints[rightSideEndPointIndex].y - cached[wallAtEndRightSideStartPointIndex].y) < epsilon {
                            wallPoints[rightSideEndPointIndex] = cached[wallAtEndRightSideStartPointIndex]
                        }
                    }
                } else if wallAtEndJoinedAtEnd {
                    wallPoints[leftSideEndPointIndex] = computeIntersection(
                        wallPoints[leftSideEndPointIndex],
                        wallPoints[leftSideEndPointIndex - 1],
                        wallAtEndPoints[wallAtEndRightSideEndPointIndex],
                        wallAtEndPoints[wallAtEndRightSideEndPointIndex + 1],
                        limit: limit
                    )
                    wallPoints[rightSideEndPointIndex] = computeIntersection(
                        wallPoints[rightSideEndPointIndex],
                        wallPoints[rightSideEndPointIndex + 1],
                        wallAtEndPoints[wallAtEndLeftSideEndPointIndex],
                        wallAtEndPoints[wallAtEndLeftSideEndPointIndex - 1],
                        limit: limit
                    )

                    if let cached = cachedEndPoints {
                        if abs(wallPoints[leftSideEndPointIndex].x - cached[wallAtEndRightSideEndPointIndex].x) < epsilon
                            && abs(wallPoints[leftSideEndPointIndex].y - cached[wallAtEndRightSideEndPointIndex].y) < epsilon {
                            wallPoints[leftSideEndPointIndex] = cached[wallAtEndRightSideEndPointIndex]
                        }
                        if abs(wallPoints[rightSideEndPointIndex].x - cached[wallAtEndLeftSideEndPointIndex].x) < epsilon
                            && abs(wallPoints[rightSideEndPointIndex].y - cached[wallAtEndLeftSideEndPointIndex].y) < epsilon {
                            wallPoints[rightSideEndPointIndex] = cached[wallAtEndLeftSideEndPointIndex]
                        }
                    }
                }
            }

            outlinesCache[wall.id] = wallPoints
        }

        return outlinesCache
    }

    private static func unjoinedShapePoints(_ wall: WallGeometryInput) -> [PlanPoint] {
        let xStart = wall.start.x
        let yStart = wall.start.y
        let xEnd = wall.end.x
        let yEnd = wall.end.y
        let dx = xEnd - xStart
        let dy = yEnd - yStart
        let distSq = dx * dx + dy * dy

        if let arcExtent = wall.arcExtent, arcExtent != 0.0, distSq > 1E-10 {
            let center = arcCircleCenter(wall, startToEndDist: sqrt(distSq), arcExtent: arcExtent)
            var startAngle = atan2(center.y - yStart, center.x - xStart)
            startAngle += 2.0 * atan2(yStart - yEnd, xEnd - xStart)
            let arcCircleRadius = hypot(center.x - xStart, center.y - yStart)
            let exteriorArcRadius = arcCircleRadius + wall.thickness / 2.0
            let interiorArcRadius = max(0.0, arcCircleRadius - wall.thickness / 2.0)
            let exteriorArcLength = exteriorArcRadius * abs(arcExtent)
            var angleDelta = arcExtent / sqrt(exteriorArcLength)
            var angleStepCount = Int(arcExtent / angleDelta)

            if abs(arcExtent - Double(angleStepCount) * angleDelta) > 1E-6 {
                angleStepCount += 1
                angleDelta = arcExtent / Double(angleStepCount)
            }

            var wallPoints: [PlanPoint] = []
            wallPoints.reserveCapacity((angleStepCount + 1) * 2)

            for i in 0...angleStepCount {
                let angle = startAngle + arcExtent - Double(i) * angleDelta
                let cosA = cos(angle)
                let sinA = sin(angle)
                let interiorArcPoint = PlanPoint(
                    center.x + interiorArcRadius * cosA,
                    center.y - interiorArcRadius * sinA
                )
                let exteriorArcPoint = PlanPoint(
                    center.x + exteriorArcRadius * cosA,
                    center.y - exteriorArcRadius * sinA
                )
                if angleDelta > 0 {
                    wallPoints.insert(interiorArcPoint, at: i)
                    wallPoints.insert(exteriorArcPoint, at: wallPoints.count - 1 - i)
                } else {
                    wallPoints.insert(exteriorArcPoint, at: i)
                    wallPoints.insert(interiorArcPoint, at: wallPoints.count - 1 - i)
                }
            }
            return wallPoints
        } else {
            let angle = atan2(dy, dx)
            let sinA = sin(angle)
            let cosA = cos(angle)
            let halfThickness = wall.thickness / 2.0
            let offX = sinA * halfThickness
            let offY = cosA * halfThickness
            return [
                PlanPoint(xStart + offX, yStart - offY),
                PlanPoint(xEnd + offX, yEnd - offY),
                PlanPoint(xEnd - offX, yEnd + offY),
                PlanPoint(xStart - offX, yStart + offY),
            ]
        }
    }

    private static func arcCircleCenter(_ wall: WallGeometryInput, startToEndDist: Double, arcExtent: Double) -> PlanPoint {
        let wallToStartPointArcCircleCenterAngle = abs(arcExtent) > .pi
            ? -(.pi + arcExtent) / 2.0
            : (.pi - arcExtent) / 2.0
        let arcCircleCenterToWallDistance = -tan(wallToStartPointArcCircleCenterAngle) * startToEndDist / 2.0
        let xMiddlePoint = (wall.start.x + wall.end.x) / 2.0
        let yMiddlePoint = (wall.start.y + wall.end.y) / 2.0
        let angle = atan2(wall.start.x - wall.end.x, wall.end.y - wall.start.y)
        return PlanPoint(
            xMiddlePoint + arcCircleCenterToWallDistance * cos(angle),
            yMiddlePoint + arcCircleCenterToWallDistance * sin(angle)
        )
    }

    private static func signum(_ v: Double) -> Double {
        if v > 0 { return 1.0 }
        if v < 0 { return -1.0 }
        return 0.0
    }

    private static func computeIntersection(
        _ point1: PlanPoint,
        _ point2: PlanPoint,
        _ point3: PlanPoint,
        _ point4: PlanPoint,
        limit: Double
    ) -> PlanPoint {
        let alpha1 = (point2.y - point1.y) / (point2.x - point1.x)
        let alpha2 = (point4.y - point3.y) / (point4.x - point3.x)

        guard alpha1 != alpha2 else {
            return point1
        }

        var x = point1.x
        var y = point1.y

        if abs(alpha1) > 4000.0 {
            if abs(alpha2) < 4000.0 {
                x = point1.x
                let beta2 = point4.y - alpha2 * point4.x
                y = alpha2 * x + beta2
            }
        } else if abs(alpha2) > 4000.0 {
            if abs(alpha1) < 4000.0 {
                x = point3.x
                let beta1 = point2.y - alpha1 * point2.x
                y = alpha1 * x + beta1
            }
        } else {
            let sameSignum = signum(alpha1) == signum(alpha2)
            let ratio = abs(alpha1) > abs(alpha2) ? alpha1 / alpha2 : alpha2 / alpha1
            if abs(alpha1 - alpha2) > 1E-5 && (!sameSignum || ratio > 1.004) {
                let beta1 = point2.y - alpha1 * point2.x
                let beta2 = point4.y - alpha2 * point4.x
                x = (beta2 - beta1) / (alpha1 - alpha2)
                y = alpha1 * x + beta1
            }
        }

        let dx = x - point1.x
        let dy = y - point1.y
        if dx * dx + dy * dy < limit * limit {
            return PlanPoint(x, y)
        }
        return point1
    }
}
