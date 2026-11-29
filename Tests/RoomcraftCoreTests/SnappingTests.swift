import XCTest
@testable import RoomcraftCore

final class SnappingTests: XCTestCase {
    private let tol = 1e-6

    private func assertPointEqual(_ actual: PlanPoint, _ expected: PlanPoint, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(actual.x, expected.x, accuracy: tol, file: file, line: line)
        XCTAssertEqual(actual.y, expected.y, accuracy: tol, file: file, line: line)
    }

    func testPieceFootprintCornersAtZeroAngle() {
        let piece = PieceFootprint(id: "p", center: PlanPoint(100, 200), width: 80, depth: 40, angle: 0)
        let corners = piece.corners
        XCTAssertEqual(corners.count, 4)
        assertPointEqual(corners[0], PlanPoint(60, 180))   // back-left
        assertPointEqual(corners[1], PlanPoint(140, 180))  // back-right
        assertPointEqual(corners[2], PlanPoint(140, 220))  // front-right
        assertPointEqual(corners[3], PlanPoint(60, 220))   // front-left
    }

    func testPieceFootprintCornersRotatedPiAndHalfPi() {
        let rotatedPi = PieceFootprint(id: "p1", center: PlanPoint(0, 0), width: 100, depth: 50, angle: .pi)
        assertPointEqual(rotatedPi.corners[0], PlanPoint(50, 25))
        assertPointEqual(rotatedPi.corners[1], PlanPoint(-50, 25))
        assertPointEqual(rotatedPi.corners[2], PlanPoint(-50, -25))
        assertPointEqual(rotatedPi.corners[3], PlanPoint(50, -25))

        let rotated90 = PieceFootprint(id: "p2", center: PlanPoint(10, 20), width: 100, depth: 50, angle: .pi / 2)
        // back (0, -25) rotates clockwise (+90 deg on screen) to (+25, 0)
        assertPointEqual(rotated90.corners[0], PlanPoint(10 + 25, 20 - 50))
        assertPointEqual(rotated90.corners[1], PlanPoint(10 + 25, 20 + 50))
        assertPointEqual(rotated90.corners[2], PlanPoint(10 - 25, 20 + 50))
        assertPointEqual(rotated90.corners[3], PlanPoint(10 - 25, 20 - 50))
    }

    func testGridStepZoomLevels() {
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 4), 1, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 2), 2, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 1), 5, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 0.4), 10, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 0.2), 20, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 0.1), 50, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 0.02), 100, accuracy: tol)
        XCTAssertEqual(PlanSnapping.gridStep(pixelsPerCm: 0), 100, accuracy: tol)
    }

    func testSnapLengthEnabledAndDisabled() {
        let enabled = SnapSettings(enabled: true, pixelsPerCm: 1)
        XCTAssertEqual(PlanSnapping.snapLength(123.4, settings: enabled), 125, accuracy: tol)
        XCTAssertEqual(PlanSnapping.snapLength(-123.4, settings: enabled), -125, accuracy: tol)

        let disabled = SnapSettings(enabled: false, pixelsPerCm: 1)
        XCTAssertEqual(PlanSnapping.snapLength(123.4, settings: disabled), 123.4, accuracy: tol)
    }

    func testSnapAngleGridAndDisabled() {
        let enabled = SnapSettings(enabled: true, pixelsPerCm: 1, angleStepDegrees: 15)
        XCTAssertEqual(PlanSnapping.snapAngle(0.30, wallAngles: [], settings: enabled), 0.2617993878, accuracy: tol)

        let disabled = SnapSettings(enabled: false, pixelsPerCm: 1, angleStepDegrees: 15)
        XCTAssertEqual(PlanSnapping.snapAngle(0.30, wallAngles: [], settings: disabled), 0.30, accuracy: tol)
    }

    func testSnapAnglePrefersNearbyWallMod90() {
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, angleStepDegrees: 15)
        XCTAssertEqual(PlanSnapping.snapAngle(0.21, wallAngles: [0.20], settings: settings), 0.20, accuracy: tol)
        // Perpendicular (mod 90 deg) to 0.20 rad wall
        let perp = 0.20 + .pi / 2
        XCTAssertEqual(PlanSnapping.snapAngle(perp + 0.01, wallAngles: [0.20], settings: settings), perp, accuracy: tol)
    }

    func testSnapAngleNormalizesToZeroToTwoPi() {
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, angleStepDegrees: 15)
        let neg = PlanSnapping.snapAngle(-0.30, wallAngles: [], settings: settings)
        XCTAssertGreaterThanOrEqual(neg, 0)
        XCTAssertLessThan(neg, 2 * .pi)
        XCTAssertEqual(neg, 2 * .pi - 15 * .pi / 180, accuracy: tol)

        let nearTwoPi = PlanSnapping.snapAngle(2 * .pi - 0.01, wallAngles: [], settings: settings)
        XCTAssertEqual(nearTwoPi, 0, accuracy: tol)
    }

    func testSnapPieceBackAgainstBottomWallFace() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let piece = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 100, depth: 50, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(200, 33), walls: [wall], others: [], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(200, 30))
        XCTAssertEqual(snapped.angle, 0, accuracy: tol)
        XCTAssertEqual(snapped.wallId, "w")
        XCTAssertNil(snapped.depth)
        XCTAssertEqual(snapped.guides.filter { $0.kind == .wall }.count, 1)
    }

    func testSnapPieceAutoRotatesBackAgainstTopWallFace() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let piece = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 100, depth: 50, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(200, -40), walls: [wall], others: [], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(200, -30))
        XCTAssertEqual(snapped.angle, .pi, accuracy: tol)
        XCTAssertEqual(snapped.wallId, "w")
        XCTAssertEqual(snapped.guides.filter { $0.kind == .wall }.count, 1)
    }

    func testSnapPieceAgainstVerticalWall() {
        let wall = WallGeometryInput(id: "wv", start: PlanPoint(300, 0), end: PlanPoint(300, 400), thickness: 10)
        let piece = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 100, depth: 50, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        // Left face of downward vertical wall is at x = 295; piece back points +x => angle pi/2
        let leftSide = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(267, 150), walls: [wall], others: [], settings: settings)
        assertPointEqual(leftSide.center, PlanPoint(270, 150))
        XCTAssertEqual(leftSide.angle, .pi / 2, accuracy: tol)
        XCTAssertEqual(leftSide.wallId, "wv")

        // Right face is at x = 305; piece back points -x => angle 3*pi/2
        let rightSide = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(333, 150), walls: [wall], others: [], settings: settings)
        assertPointEqual(rightSide.center, PlanPoint(330, 150))
        XCTAssertEqual(rightSide.angle, 3 * .pi / 2, accuracy: tol)
        XCTAssertEqual(rightSide.wallId, "wv")
    }

    func testSnapDoorIntoWallAndKeepOppositeFacing() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let door = PieceFootprint(id: "d", center: PlanPoint(0, 0), width: 90, depth: 20, angle: 0, isDoorOrWindow: true)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(door, proposedCenter: PlanPoint(100, 4), walls: [wall], others: [], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(100, 0))
        XCTAssertEqual(snapped.angle, 0, accuracy: tol)
        XCTAssertEqual(snapped.depth ?? -1, 10, accuracy: tol)
        XCTAssertEqual(snapped.wallId, "w")
        XCTAssertEqual(snapped.guides.filter { $0.kind == .wall }.count, 1)

        let oppositeDoor = PieceFootprint(id: "d2", center: PlanPoint(0, 0), width: 90, depth: 20, angle: .pi, isDoorOrWindow: true)
        let snappedOpp = PlanSnapping.snapPiece(oppositeDoor, proposedCenter: PlanPoint(100, -4), walls: [wall], others: [], settings: settings)
        assertPointEqual(snappedOpp.center, PlanPoint(100, 0))
        XCTAssertEqual(snappedOpp.angle, .pi, accuracy: tol)
        XCTAssertEqual(snappedOpp.depth ?? -1, 10, accuracy: tol)
    }

    func testSnapDoorOutsideWallFallsBackToGrid() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let door = PieceFootprint(id: "d", center: PlanPoint(0, 0), width: 90, depth: 20, angle: 0, isDoorOrWindow: true)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(door, proposedCenter: PlanPoint(452, 4), walls: [wall], others: [], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(450, 5))
        XCTAssertNil(snapped.wallId)
        XCTAssertNil(snapped.depth)
    }

    func testSnapPieceFarFromWallRoundsToGrid() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let piece = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 100, depth: 50, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(200, 200), walls: [wall], others: [], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(200, 200))
        XCTAssertNil(snapped.wallId)

        let rounded = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(202, 203), walls: [wall], others: [], settings: settings)
        assertPointEqual(rounded.center, PlanPoint(200, 205))
        XCTAssertNil(rounded.wallId)
    }

    func testSnapPieceAlignmentLeftEdge() {
        let other = PieceFootprint(id: "o", center: PlanPoint(100, 200), width: 60, depth: 60, angle: 0)
        let moving = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 40, depth: 40, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(moving, proposedCenter: PlanPoint(92, 300), walls: [], others: [other], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(90, 300))
        let alignGuides = snapped.guides.filter { $0.kind == .alignment }
        XCTAssertGreaterThanOrEqual(alignGuides.count, 1)
        assertPointEqual(alignGuides[0].from, PlanPoint(70, 170))
        assertPointEqual(alignGuides[0].to, PlanPoint(70, 320))
    }

    func testSnapPieceAlignmentCenterMod90AndIgnoresDifferentAngle() {
        let rotated90 = PieceFootprint(id: "o90", center: PlanPoint(200, 100), width: 60, depth: 40, angle: .pi / 2)
        let diagonal = PieceFootprint(id: "odiag", center: PlanPoint(204, 300), width: 40, depth: 40, angle: .pi / 4)
        let moving = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 40, depth: 40, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(moving, proposedCenter: PlanPoint(203, 300), walls: [], others: [diagonal, rotated90], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(200, 300))
        XCTAssertEqual(snapped.guides.filter { $0.kind == .alignment }.count, 1)
    }

    func testSnapPieceAlignmentAppliedAlongWallOnTopOfRule2() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let other = PieceFootprint(id: "o", center: PlanPoint(100, 30), width: 60, depth: 50, angle: 0)
        let moving = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 60, depth: 50, angle: 0)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(moving, proposedCenter: PlanPoint(104, 34), walls: [wall], others: [other], settings: settings)
        assertPointEqual(snapped.center, PlanPoint(100, 30))
        XCTAssertEqual(snapped.wallId, "w")
        XCTAssertTrue(snapped.guides.contains { $0.kind == .wall })
        XCTAssertTrue(snapped.guides.contains { $0.kind == .alignment })
    }

    func testSnapPieceDisabledReturnsExactProposedValues() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let piece = PieceFootprint(id: "m", center: PlanPoint(0, 0), width: 100, depth: 50, angle: 0.37)
        let disabled = SnapSettings(enabled: false, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapPiece(piece, proposedCenter: PlanPoint(202.3, 33.7), walls: [wall], others: [], settings: disabled)
        XCTAssertEqual(snapped.center, PlanPoint(202.3, 33.7))
        XCTAssertEqual(snapped.angle, 0.37)
        XCTAssertNil(snapped.wallId)
        XCTAssertNil(snapped.depth)
        XCTAssertTrue(snapped.guides.isEmpty)
    }

    func testSnapWallEndGridAndAngle() {
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10, angleStepDegrees: 15)
        let snapped = PlanSnapping.snapWallEnd(start: PlanPoint(0, 0), proposedEnd: PlanPoint(198, 12), walls: [], settings: settings)

        assertPointEqual(snapped.end, PlanPoint(200, 0))
        XCTAssertNil(snapped.joinedWallId)
        XCTAssertEqual(snapped.length, 200, accuracy: tol)
        XCTAssertEqual(snapped.angleDegrees, 0, accuracy: tol)
        XCTAssertTrue(snapped.guides.contains { $0.kind == .length && $0.label == "200 cm" })
        XCTAssertTrue(snapped.guides.contains { $0.kind == .angle && $0.label == "0 deg" })
    }

    func testSnapWallEndParallelToExistingWall() {
        let wallAngle = 0.20 // ~11.46 deg in screen radians
        let existing = WallGeometryInput(
            id: "w1",
            start: PlanPoint(0, 100),
            end: PlanPoint(200 * cos(wallAngle), 100 + 200 * sin(wallAngle)),
            thickness: 10
        )
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10, angleStepDegrees: 15)
        let proposedAngle = 0.21
        let proposed = PlanPoint(100 * cos(proposedAngle), 100 * sin(proposedAngle))

        let snapped = PlanSnapping.snapWallEnd(start: PlanPoint(0, 0), proposedEnd: proposed, walls: [existing], settings: settings)
        XCTAssertEqual(snapped.length, 100, accuracy: tol)
        assertPointEqual(snapped.end, PlanPoint(100 * cos(wallAngle), 100 * sin(wallAngle)))
    }

    func testSnapWallEndJoinsExistingEndpoint() {
        let wall = WallGeometryInput(id: "wJoin", start: PlanPoint(200, 3), end: PlanPoint(200, 300), thickness: 10)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapWallEnd(start: PlanPoint(0, 0), proposedEnd: PlanPoint(198, 4), walls: [wall], settings: settings)
        assertPointEqual(snapped.end, PlanPoint(200, 3))
        XCTAssertEqual(snapped.joinedWallId, "wJoin")
        XCTAssertEqual(snapped.length, hypot(200, 3), accuracy: tol)
    }

    func testSnapWallEndDisabledReturnsExactInput() {
        let wall = WallGeometryInput(id: "wJoin", start: PlanPoint(200, 3), end: PlanPoint(200, 300), thickness: 10)
        let disabled = SnapSettings(enabled: false, pixelsPerCm: 1, thresholdPixels: 10)

        let snapped = PlanSnapping.snapWallEnd(start: PlanPoint(0, 0), proposedEnd: PlanPoint(198, 4), walls: [wall], settings: disabled)
        XCTAssertEqual(snapped.end, PlanPoint(198, 4))
        XCTAssertNil(snapped.joinedWallId)
        XCTAssertTrue(snapped.guides.isEmpty)
    }

    func testSnapPointWallEndpointOutlineCornerGridAndDisabled() {
        let wall = WallGeometryInput(id: "w", start: PlanPoint(0, 0), end: PlanPoint(400, 0), thickness: 10)
        let settings = SnapSettings(enabled: true, pixelsPerCm: 1, thresholdPixels: 10)

        assertPointEqual(PlanSnapping.snapPoint(PlanPoint(1, 2), walls: [wall], settings: settings), PlanPoint(0, 0))
        // Outline corner at (0, 5) is closer to (1, 4.5) than endpoint (0, 0)
        assertPointEqual(PlanSnapping.snapPoint(PlanPoint(1, 4.5), walls: [wall], settings: settings), PlanPoint(0, 5))
        // Far from wall -> rounded to grid (step 5)
        assertPointEqual(PlanSnapping.snapPoint(PlanPoint(123.4, 201.1), walls: [wall], settings: settings), PlanPoint(125, 200))

        let disabled = SnapSettings(enabled: false, pixelsPerCm: 1, thresholdPixels: 10)
        XCTAssertEqual(PlanSnapping.snapPoint(PlanPoint(1, 2), walls: [wall], settings: disabled), PlanPoint(1, 2))
    }
}
