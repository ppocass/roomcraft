import Foundation

extension XDocument {
    private struct GroupBounds {
        var x: Double
        var y: Double
        var width: Double
        var depth: Double
        var height: Double
        var elevation: Double
    }

    mutating func groupPiecesImpl(_ ids: [String], name: String) throws -> String {
        guard root.name == "home" else { throw HomeError.notAHome }
        let homeId = root.attribute("id") ?? "home"
        guard ids.count >= 2 else {
            throw HomeError.badAttribute(elementId: ids.first ?? homeId, attribute: "ids")
        }
        guard Set(ids).count == ids.count else {
            throw HomeError.badAttribute(elementId: ids.first ?? homeId, attribute: "ids")
        }

        var topLevelById: [String: (index: Int, element: XElement)] = [:]
        for (index, node) in root.children.enumerated() {
            if case .element(let el) = node, let elId = el.attribute("id") {
                topLevelById[elId] = (index, el)
            }
        }

        var expectedLevel: String?
        var hasSetExpectedLevel = false
        for id in ids {
            guard let (_, el) = topLevelById[id] else {
                if element(id: id) != nil {
                    throw HomeError.badAttribute(elementId: id, attribute: "id")
                }
                throw HomeError.unknownId(id)
            }
            guard Self.isPieceElementName(el.name) else {
                throw HomeError.badAttribute(elementId: id, attribute: "id")
            }
            let level = el.attribute("level")
            if !hasSetExpectedLevel {
                expectedLevel = level
                hasSetExpectedLevel = true
            } else if level != expectedLevel {
                throw HomeError.badAttribute(elementId: id, attribute: "level")
            }
        }

        let targetIds = Set(ids)
        var selectedIndices = Set<Int>()
        var children: [XElement] = []
        children.reserveCapacity(ids.count)
        var firstChildIndex: Int?

        for (index, node) in root.children.enumerated() {
            if case .element(var el) = node,
               let elId = el.attribute("id"),
               targetIds.contains(elId) {
                if firstChildIndex == nil {
                    firstChildIndex = index
                }
                selectedIndices.insert(index)
                el.setAttribute("level", nil)
                children.append(el)
            }
        }

        guard let insertIndex = firstChildIndex, children.count == ids.count else {
            throw HomeError.badAttribute(elementId: homeId, attribute: "ids")
        }

        let bounds = try Self.computeGroupBounds(children: children, groupAngle: 0)
        let groupId = Self.freshSh3dId(for: "furnitureGroup")

        var group = XElement(name: "furnitureGroup")
        group.setAttribute("id", groupId)
        group.setAttribute("name", name)
        if let expectedLevel {
            group.setAttribute("level", expectedLevel)
        }
        group.setAttribute("x", sh3dNumber(bounds.x))
        group.setAttribute("y", sh3dNumber(bounds.y))
        group.setAttribute("angle", sh3dNumber(0))
        group.setAttribute("width", sh3dNumber(bounds.width))
        group.setAttribute("depth", sh3dNumber(bounds.depth))
        group.setAttribute("height", sh3dNumber(bounds.height))
        group.setAttribute("elevation", sh3dNumber(bounds.elevation))

        let anyVisible = children.contains { $0.attribute("visible") != "false" }
        if !anyVisible {
            group.setAttribute("visible", "false")
        }
        let allMovable = children.allSatisfy { $0.attribute("movable") != "false" }
        if !allMovable {
            group.setAttribute("movable", "false")
        }

        group.children = children.map { .element($0) }

        var newChildren: [XNode] = []
        newChildren.reserveCapacity(root.children.count - children.count + 1)
        for (index, node) in root.children.enumerated() {
            if index == insertIndex {
                newChildren.append(.element(group))
            }
            if !selectedIndices.contains(index) {
                newChildren.append(node)
            }
        }
        root.children = newChildren
        return groupId
    }

    mutating func ungroupPiecesImpl(_ groupId: String) throws -> [String] {
        guard root.name == "home" else { throw HomeError.notAHome }
        var copy = self
        guard let childIds = try Self.ungroupInParent(&copy.root, groupId: groupId, isTopLevel: true) else {
            if element(id: groupId) != nil {
                throw HomeError.badAttribute(elementId: groupId, attribute: "id")
            }
            throw HomeError.unknownId(groupId)
        }
        self = copy
        return childIds
    }

    mutating func movePieceImpl(id: String, x: Double, y: Double, angle: Double? = nil) throws {
        var copy = self
        var found = false
        try Self.mutatePieceAndAncestors(in: &copy.root, targetId: id, found: &found) { el in
            if el.name == "furnitureGroup" {
                try Self.applyMoveGroup(&el, x: x, y: y, angle: angle)
            } else {
                el.setAttribute("x", sh3dNumber(x))
                el.setAttribute("y", sh3dNumber(y))
                if let angle {
                    el.setAttribute("angle", sh3dNumber(angle))
                }
            }
        }
        if !found {
            throw HomeError.unknownId(id)
        }
        self = copy
    }

    mutating func resizePieceImpl(id: String, width: Double, depth: Double, height: Double) throws {
        var copy = self
        var found = false
        try Self.mutatePieceAndAncestors(in: &copy.root, targetId: id, found: &found) { el in
            if el.name == "furnitureGroup" {
                try Self.applyResizeGroup(&el, width: width, depth: depth, height: height)
            } else {
                el.setAttribute("width", sh3dNumber(width))
                el.setAttribute("depth", sh3dNumber(depth))
                el.setAttribute("height", sh3dNumber(height))
            }
        }
        if !found {
            throw HomeError.unknownId(id)
        }
        self = copy
    }

    mutating func setPieceElevationImpl(id: String, elevation: Double) throws {
        guard root.name == "home" else { throw HomeError.notAHome }
        guard elevation.isFinite else { throw HomeError.badAttribute(elementId: id, attribute: "elevation") }
        var copy = self
        var found = false
        try Self.mutatePieceAndAncestors(in: &copy.root, targetId: id, found: &found) { el in
            if el.name == "furnitureGroup" {
                try Self.applySetGroupElevation(&el, elevation: elevation)
            } else {
                el.setAttribute("elevation", sh3dNumber(elevation))
            }
        }
        if !found {
            throw HomeError.unknownId(id)
        }
        self = copy
    }

    private static func isPieceElementName(_ name: String) -> Bool {
        sh3dKindOrder(name) == 0
    }

    private static func ungroupInParent(
        _ parent: inout XElement,
        groupId: String,
        isTopLevel: Bool
    ) throws -> [String]? {
        for i in parent.children.indices {
            guard case .element(var child) = parent.children[i] else { continue }
            if child.attribute("id") == groupId {
                guard child.name == "furnitureGroup" else {
                    throw HomeError.badAttribute(elementId: groupId, attribute: "id")
                }
                let groupLevel = child.attribute("level")
                var restoredNodes: [XNode] = []
                var childIds: [String] = []
                for var piece in child.childElements where isPieceElementName(piece.name) {
                    if isTopLevel, let groupLevel, piece.attribute("level") == nil {
                        piece.setAttribute("level", groupLevel)
                    }
                    if let cid = piece.attribute("id") {
                        childIds.append(cid)
                    }
                    restoredNodes.append(.element(piece))
                }
                parent.children.replaceSubrange(i...i, with: restoredNodes)
                return childIds
            }
            if child.name == "furnitureGroup" {
                if let ids = try ungroupInParent(&child, groupId: groupId, isTopLevel: false) {
                    parent.children[i] = .element(child)
                    return ids
                }
            }
        }
        return nil
    }

    private static func mutatePieceAndAncestors(
        in element: inout XElement,
        targetId: String,
        found: inout Bool,
        _ change: (inout XElement) throws -> Void
    ) throws {
        for i in element.children.indices {
            if case .element(var child) = element.children[i] {
                if child.attribute("id") == targetId {
                    try change(&child)
                    element.children[i] = .element(child)
                    found = true
                    return
                }
                try mutatePieceAndAncestors(in: &child, targetId: targetId, found: &found, change)
                if found {
                    if child.name == "furnitureGroup" {
                        try refreshGroupBounds(&child)
                    }
                    element.children[i] = .element(child)
                    return
                }
            }
        }
    }

    private static func refreshGroupBounds(_ group: inout XElement) throws {
        let groupId = group.attribute("id") ?? "furnitureGroup"
        let pieces = group.childElements.filter { isPieceElementName($0.name) }
        guard !pieces.isEmpty else { return }
        let angle = try optionalNumber(group, "angle", elementId: groupId) ?? 0
        let bounds = try computeGroupBounds(children: pieces, groupAngle: angle)
        group.setAttribute("x", sh3dNumber(bounds.x))
        group.setAttribute("y", sh3dNumber(bounds.y))
        group.setAttribute("width", sh3dNumber(bounds.width))
        group.setAttribute("depth", sh3dNumber(bounds.depth))
        group.setAttribute("height", sh3dNumber(bounds.height))
        group.setAttribute("elevation", sh3dNumber(bounds.elevation))
    }

    private static func applyMoveGroup(_ group: inout XElement, x: Double, y: Double, angle: Double?) throws {
        let groupId = group.attribute("id") ?? "furnitureGroup"
        let pieces = group.childElements.filter { isPieceElementName($0.name) }
        let oldAngle = try optionalNumber(group, "angle", elementId: groupId) ?? 0

        let oldX: Double
        let oldY: Double
        if let attrX = try optionalNumber(group, "x", elementId: groupId),
           let attrY = try optionalNumber(group, "y", elementId: groupId) {
            oldX = attrX
            oldY = attrY
        } else {
            let bounds = try computeGroupBounds(children: pieces, groupAngle: oldAngle)
            oldX = bounds.x
            oldY = bounds.y
        }

        let targetAngle = angle ?? oldAngle
        let angleDelta = targetAngle - oldAngle
        let cosDelta = cos(angleDelta)
        let sinDelta = sin(angleDelta)

        group.setAttribute("x", sh3dNumber(x))
        group.setAttribute("y", sh3dNumber(y))
        if let angle {
            group.setAttribute("angle", sh3dNumber(normalizeAngle(angle)))
        }

        for i in group.children.indices {
            guard case .element(var child) = group.children[i],
                  isPieceElementName(child.name) else { continue }
            let childId = child.attribute("id") ?? child.name
            let childOldAngle = try optionalNumber(child, "angle", elementId: childId) ?? 0
            let (childOldX, childOldY) = try piecePosition(child, fallbackAngle: childOldAngle)

            let relX = childOldX - oldX
            let relY = childOldY - oldY
            let childNewX = x + (relX * cosDelta - relY * sinDelta)
            let childNewY = y + (relX * sinDelta + relY * cosDelta)
            let childNewAngle: Double? = angle != nil ? normalizeAngle(childOldAngle + angleDelta) : nil

            if child.name == "furnitureGroup" {
                try applyMoveGroup(&child, x: childNewX, y: childNewY, angle: childNewAngle)
            } else {
                child.setAttribute("x", sh3dNumber(childNewX))
                child.setAttribute("y", sh3dNumber(childNewY))
                if let childNewAngle {
                    child.setAttribute("angle", sh3dNumber(childNewAngle))
                }
            }
            group.children[i] = .element(child)
        }
    }

    private static func applySetGroupElevation(_ group: inout XElement, elevation: Double) throws {
        let groupId = group.attribute("id") ?? "furnitureGroup"
        let oldElevation: Double
        if let attrElev = try optionalNumber(group, "elevation", elementId: groupId) {
            oldElevation = attrElev
        } else {
            let pieces = group.childElements.filter { isPieceElementName($0.name) }
            oldElevation = try computeGroupBounds(children: pieces, groupAngle: 0).elevation
        }
        let delta = elevation - oldElevation
        group.setAttribute("elevation", sh3dNumber(elevation))

        for i in group.children.indices {
            guard case .element(var child) = group.children[i],
                  isPieceElementName(child.name) else { continue }
            let childId = child.attribute("id") ?? child.name
            let childOldElevation = try optionalNumber(child, "elevation", elementId: childId) ?? 0
            let childNewElevation = childOldElevation + delta
            if child.name == "furnitureGroup" {
                try applySetGroupElevation(&child, elevation: childNewElevation)
            } else {
                child.setAttribute("elevation", sh3dNumber(childNewElevation))
            }
            group.children[i] = .element(child)
        }
    }

    private static func applyResizeGroup(_ group: inout XElement, width: Double, depth: Double, height: Double) throws {
        let groupId = group.attribute("id") ?? "furnitureGroup"
        let pieces = group.childElements.filter { isPieceElementName($0.name) }
        let groupAngle = try optionalNumber(group, "angle", elementId: groupId) ?? 0
        let computed = try computeGroupBounds(children: pieces, groupAngle: groupAngle)

        let groupX = try optionalNumber(group, "x", elementId: groupId) ?? computed.x
        let groupY = try optionalNumber(group, "y", elementId: groupId) ?? computed.y
        let oldWidth = try optionalNumber(group, "width", elementId: groupId) ?? computed.width
        let oldDepth = try optionalNumber(group, "depth", elementId: groupId) ?? computed.depth
        let oldHeight = try optionalNumber(group, "height", elementId: groupId) ?? computed.height
        let groupElevation = try optionalNumber(group, "elevation", elementId: groupId) ?? computed.elevation

        let widthFactor = oldWidth > 0 ? width / oldWidth : 1.0
        let depthFactor = oldDepth > 0 ? depth / oldDepth : 1.0
        let heightFactor = oldHeight > 0 ? height / oldHeight : 1.0
        let isUniformXY = abs(widthFactor - depthFactor) < 1e-12

        group.setAttribute("width", sh3dNumber(width))
        group.setAttribute("depth", sh3dNumber(depth))
        group.setAttribute("height", sh3dNumber(height))

        let cosAngle = cos(groupAngle)
        let sinAngle = sin(groupAngle)

        for i in group.children.indices {
            guard case .element(var child) = group.children[i],
                  isPieceElementName(child.name) else { continue }
            let childId = child.attribute("id") ?? child.name
            let childAngle = try optionalNumber(child, "angle", elementId: childId) ?? 0
            let (childOldX, childOldY) = try piecePosition(child, fallbackAngle: childAngle)
            let childOldElevation = try optionalNumber(child, "elevation", elementId: childId) ?? 0
            let childOldWidth: Double
            let childOldDepth: Double
            let childOldHeight: Double
            if child.name == "furnitureGroup" {
                let childPieces = child.childElements.filter { isPieceElementName($0.name) }
                let childBounds = try computeGroupBounds(children: childPieces, groupAngle: childAngle)
                childOldWidth = try optionalNumber(child, "width", elementId: childId) ?? childBounds.width
                childOldDepth = try optionalNumber(child, "depth", elementId: childId) ?? childBounds.depth
                childOldHeight = try optionalNumber(child, "height", elementId: childId) ?? childBounds.height
            } else {
                childOldWidth = try requiredNumber(child, "width", elementId: childId)
                childOldDepth = try requiredNumber(child, "depth", elementId: childId)
                childOldHeight = try requiredNumber(child, "height", elementId: childId)
            }

            let childNewWidth: Double
            let childNewDepth: Double
            if isUniformXY {
                childNewWidth = childOldWidth * widthFactor
                childNewDepth = childOldDepth * depthFactor
            } else {
                let angleDelta = childAngle - groupAngle
                let absCos = abs(cos(angleDelta))
                let absSin = abs(sin(angleDelta))
                // Matches HomeFurnitureGroup.setWidth followed by setDepth
                let w1 = childOldWidth + childOldWidth * (widthFactor - 1.0) * absCos
                let d1 = childOldDepth + childOldDepth * (widthFactor - 1.0) * absSin
                childNewWidth = w1 + w1 * (depthFactor - 1.0) * absSin
                childNewDepth = d1 + d1 * (depthFactor - 1.0) * absCos
            }
            let childNewHeight = childOldHeight * heightFactor

            // Rotate child center to group's local frame, scale, and rotate back
            let dx = childOldX - groupX
            let dy = childOldY - groupY
            let localX = (dx * cosAngle + dy * sinAngle) * widthFactor
            let localY = (dx * -sinAngle + dy * cosAngle) * depthFactor
            let childNewX = groupX + (localX * cosAngle - localY * sinAngle)
            let childNewY = groupY + (localX * sinAngle + localY * cosAngle)
            let childNewElevation = groupElevation + (childOldElevation - groupElevation) * heightFactor

            if child.name == "furnitureGroup" {
                try applyMoveGroup(&child, x: childNewX, y: childNewY, angle: nil)
                try applySetGroupElevation(&child, elevation: childNewElevation)
                try applyResizeGroup(&child, width: childNewWidth, depth: childNewDepth, height: childNewHeight)
            } else {
                child.setAttribute("x", sh3dNumber(childNewX))
                child.setAttribute("y", sh3dNumber(childNewY))
                if child.attribute("elevation") != nil || childNewElevation != 0 {
                    child.setAttribute("elevation", sh3dNumber(childNewElevation))
                }
                child.setAttribute("width", sh3dNumber(childNewWidth))
                child.setAttribute("depth", sh3dNumber(childNewDepth))
                child.setAttribute("height", sh3dNumber(childNewHeight))
                if let wInPlan = try optionalNumber(child, "widthInPlan", elementId: childId), childOldWidth > 0 {
                    child.setAttribute("widthInPlan", sh3dNumber(wInPlan * (childNewWidth / childOldWidth)))
                }
                if let dInPlan = try optionalNumber(child, "depthInPlan", elementId: childId), childOldDepth > 0 {
                    child.setAttribute("depthInPlan", sh3dNumber(dInPlan * (childNewDepth / childOldDepth)))
                }
                if let hInPlan = try optionalNumber(child, "heightInPlan", elementId: childId) {
                    child.setAttribute("heightInPlan", sh3dNumber(hInPlan * heightFactor))
                }
            }
            group.children[i] = .element(child)
        }
    }

    private static func piecePosition(_ el: XElement, fallbackAngle: Double) throws -> (Double, Double) {
        let elId = el.attribute("id") ?? el.name
        if el.name == "furnitureGroup" {
            if let x = try optionalNumber(el, "x", elementId: elId),
               let y = try optionalNumber(el, "y", elementId: elId) {
                return (x, y)
            }
            let pieces = el.childElements.filter { isPieceElementName($0.name) }
            let bounds = try computeGroupBounds(children: pieces, groupAngle: fallbackAngle)
            return (bounds.x, bounds.y)
        }
        return (
            try requiredNumber(el, "x", elementId: elId),
            try requiredNumber(el, "y", elementId: elId)
        )
    }

    private static func collectLeafPieces(from elements: [XElement]) -> [XElement] {
        var result: [XElement] = []
        for el in elements where isPieceElementName(el.name) {
            if el.name == "furnitureGroup" {
                result.append(contentsOf: collectLeafPieces(from: el.childElements))
            } else {
                result.append(el)
            }
        }
        return result
    }

    private static func computeGroupBounds(children: [XElement], groupAngle: Double) throws -> GroupBounds {
        let leaves = collectLeafPieces(from: children)
        guard let firstLeaf = leaves.first else {
            throw HomeError.badAttribute(elementId: "furnitureGroup", attribute: "children")
        }

        let cosMinus = cos(-groupAngle)
        let sinMinus = sin(-groupAngle)
        var minX = Double.infinity
        var maxX = -Double.infinity
        var minY = Double.infinity
        var maxY = -Double.infinity
        var minElevation = Double.infinity
        var maxTop = -Double.infinity

        for leaf in leaves {
            let leafId = leaf.attribute("id") ?? firstLeaf.name
            let px = try requiredNumber(leaf, "x", elementId: leafId)
            let py = try requiredNumber(leaf, "y", elementId: leafId)
            let pw = try optionalNumber(leaf, "widthInPlan", elementId: leafId)
                ?? requiredNumber(leaf, "width", elementId: leafId)
            let pd = try optionalNumber(leaf, "depthInPlan", elementId: leafId)
                ?? requiredNumber(leaf, "depth", elementId: leafId)
            let ph = try optionalNumber(leaf, "heightInPlan", elementId: leafId)
                ?? requiredNumber(leaf, "height", elementId: leafId)
            let elev = try optionalNumber(leaf, "elevation", elementId: leafId) ?? 0
            let pAngle = try optionalNumber(leaf, "angle", elementId: leafId) ?? 0

            minElevation = min(minElevation, elev)
            maxTop = max(maxTop, elev + ph)

            let cosP = cos(pAngle)
            let sinP = sin(pAngle)
            let hw = pw / 2.0
            let hd = pd / 2.0
            let corners: [(Double, Double)] = [(-hw, -hd), (hw, -hd), (hw, hd), (-hw, hd)]
            for (lx, ly) in corners {
                let wx = px + (lx * cosP - ly * sinP)
                let wy = py + (lx * sinP + ly * cosP)
                let ux = wx * cosMinus - wy * sinMinus
                let uy = wx * sinMinus + wy * cosMinus
                minX = min(minX, ux)
                maxX = max(maxX, ux)
                minY = min(minY, uy)
                maxY = max(maxY, uy)
            }
        }

        let ucx = (minX + maxX) / 2.0
        let ucy = (minY + maxY) / 2.0
        let cosPlus = cos(groupAngle)
        let sinPlus = sin(groupAngle)
        let centerX = ucx * cosPlus - ucy * sinPlus
        let centerY = ucx * sinPlus + ucy * cosPlus

        return GroupBounds(
            x: centerX,
            y: centerY,
            width: maxX - minX,
            depth: maxY - minY,
            height: maxTop - minElevation,
            elevation: minElevation
        )
    }

    private static func normalizeAngle(_ angle: Double) -> Double {
        let twoPi = 2.0 * Double.pi
        var r = angle.truncatingRemainder(dividingBy: twoPi)
        if r < 0 { r += twoPi }
        if r >= twoPi || abs(r - twoPi) < 1e-12 { r = 0 }
        return r
    }

    private static func requiredNumber(_ element: XElement, _ attribute: String, elementId: String) throws -> Double {
        guard let value = sh3dParseNumber(element.attribute(attribute)), value.isFinite else {
            throw HomeError.badAttribute(elementId: elementId, attribute: attribute)
        }
        return value
    }

    private static func optionalNumber(_ element: XElement, _ attribute: String, elementId: String) throws -> Double? {
        guard let raw = element.attribute(attribute) else { return nil }
        guard let value = sh3dParseNumber(raw), value.isFinite else {
            throw HomeError.badAttribute(elementId: elementId, attribute: attribute)
        }
        return value
    }
}
