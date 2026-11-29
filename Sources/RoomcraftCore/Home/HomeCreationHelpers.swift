import Foundation

extension XDocument {
    static func freshSh3dId(for elementName: String) -> String {
        "\(elementName)-\(UUID().uuidString.lowercased())"
    }

    static func sh3dKindOrder(_ name: String) -> Int? {
        switch name {
        case "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit", "furnitureGroup":
            return 0
        case "wall":
            return 1
        case "room":
            return 2
        case "polyline":
            return 3
        case "dimensionLine":
            return 4
        case "label":
            return 5
        default:
            return nil
        }
    }

    mutating func insertInSH3DOrder(_ element: XElement) {
        guard let targetKind = Self.sh3dKindOrder(element.name) else {
            root.children.append(.element(element))
            return
        }

        var lastSameKindIndex: Int?
        var firstLaterKindIndex: Int?
        for (idx, node) in root.children.enumerated() {
            guard case .element(let child) = node,
                  let childKind = Self.sh3dKindOrder(child.name) else {
                continue
            }
            if childKind == targetKind {
                lastSameKindIndex = idx
            } else if childKind > targetKind && firstLaterKindIndex == nil {
                firstLaterKindIndex = idx
            }
        }

        if let idx = lastSameKindIndex {
            root.children.insert(.element(element), at: idx + 1)
        } else if let idx = firstLaterKindIndex {
            root.children.insert(.element(element), at: idx)
        } else {
            root.children.append(.element(element))
        }
    }

    func resolveWallJoin(
        targetWallId: String,
        point: PlanPoint,
        newWallId: String,
        newWallAttr: String
    ) throws -> String {
        guard let target = element(id: targetWallId) else {
            throw HomeError.unknownId(targetWallId)
        }
        guard target.name == "wall" else {
            throw HomeError.badAttribute(elementId: newWallId, attribute: newWallAttr)
        }
        guard let xStart = sh3dParseNumber(target.attribute("xStart")),
              let yStart = sh3dParseNumber(target.attribute("yStart")),
              let xEnd = sh3dParseNumber(target.attribute("xEnd")),
              let yEnd = sh3dParseNumber(target.attribute("yEnd")),
              xStart.isFinite, yStart.isFinite, xEnd.isFinite, yEnd.isFinite else {
            throw HomeError.badAttribute(elementId: targetWallId, attribute: "xStart")
        }

        let distStart = hypot(point.x - xStart, point.y - yStart)
        let distEnd = hypot(point.x - xEnd, point.y - yEnd)
        guard min(distStart, distEnd) <= 0.5 else {
            throw HomeError.badAttribute(elementId: newWallId, attribute: newWallAttr)
        }
        return distStart <= distEnd ? "wallAtStart" : "wallAtEnd"
    }

    static func removeElements(in parent: inout XElement, targetIds: Set<String>, removedIds: inout Set<String>) {
        var newChildren: [XNode] = []
        newChildren.reserveCapacity(parent.children.count)
        for node in parent.children {
            if case .element(var child) = node {
                if let childId = child.attribute("id"), targetIds.contains(childId) {
                    collectAllElementIds(in: child, into: &removedIds)
                    continue
                }
                removeElements(in: &child, targetIds: targetIds, removedIds: &removedIds)
                newChildren.append(.element(child))
            } else {
                newChildren.append(node)
            }
        }
        parent.children = newChildren
    }

    private static func collectAllElementIds(in element: XElement, into set: inout Set<String>) {
        if let id = element.attribute("id") {
            set.insert(id)
        }
        for child in element.childElements {
            collectAllElementIds(in: child, into: &set)
        }
    }

    static func clearDanglingWallJoins(in element: inout XElement, removedIds: Set<String>) {
        for i in element.children.indices {
            if case .element(var child) = element.children[i] {
                if child.name == "wall" {
                    if let startRef = child.attribute("wallAtStart"), removedIds.contains(startRef) {
                        child.setAttribute("wallAtStart", nil)
                    }
                    if let endRef = child.attribute("wallAtEnd"), removedIds.contains(endRef) {
                        child.setAttribute("wallAtEnd", nil)
                    }
                } else {
                    clearDanglingWallJoins(in: &child, removedIds: removedIds)
                }
                element.children[i] = .element(child)
            }
        }
    }

    mutating func copyAndInsertElements(
        _ originals: [XElement],
        dx: Double,
        dy: Double,
        replaceLevel: String?,
        shouldReplaceLevel: Bool
    ) throws -> [String] {
        var idMap: [String: String] = [:]
        var clones: [XElement] = []
        clones.reserveCapacity(originals.count)

        for orig in originals {
            var cloned = orig
            Self.assignFreshIds(&cloned, idMap: &idMap, isTopLevel: true)
            if dx != 0 || dy != 0 {
                try Self.translateElement(&cloned, dx: dx, dy: dy)
            }
            if shouldReplaceLevel {
                cloned.setAttribute("level", replaceLevel)
                if cloned.name == "furnitureGroup" {
                    Self.clearLevelOnDescendants(&cloned)
                }
            }
            clones.append(cloned)
        }

        var newIds: [String] = []
        newIds.reserveCapacity(clones.count)
        for var cloned in clones {
            if cloned.name == "wall" {
                Self.remapWallJoins(&cloned, idMap: idMap)
            }
            if let newId = cloned.attribute("id") {
                newIds.append(newId)
            }
            insertInSH3DOrder(cloned)
        }
        return newIds
    }

    private static func assignFreshIds(_ element: inout XElement, idMap: inout [String: String], isTopLevel: Bool) {
        if isTopLevel || sh3dKindOrder(element.name) != nil || element.attribute("id") != nil {
            let newId = freshSh3dId(for: element.name)
            if let oldId = element.attribute("id") {
                idMap[oldId] = newId
            }
            element.setAttribute("id", newId)
        }
        for i in element.children.indices {
            if case .element(var child) = element.children[i] {
                if sh3dKindOrder(child.name) != nil || child.attribute("id") != nil {
                    assignFreshIds(&child, idMap: &idMap, isTopLevel: false)
                    element.children[i] = .element(child)
                }
            }
        }
    }

    private static func clearLevelOnDescendants(_ element: inout XElement) {
        for i in element.children.indices {
            if case .element(var child) = element.children[i] {
                if sh3dKindOrder(child.name) != nil {
                    child.setAttribute("level", nil)
                    clearLevelOnDescendants(&child)
                    element.children[i] = .element(child)
                }
            }
        }
    }

    private static func remapWallJoins(_ wall: inout XElement, idMap: [String: String]) {
        if let startRef = wall.attribute("wallAtStart") {
            wall.setAttribute("wallAtStart", idMap[startRef])
        }
        if let endRef = wall.attribute("wallAtEnd") {
            wall.setAttribute("wallAtEnd", idMap[endRef])
        }
    }

    private static func translateElement(_ element: inout XElement, dx: Double, dy: Double) throws {
        let elId = element.attribute("id") ?? element.name
        switch element.name {
        case "wall", "dimensionLine":
            try shiftAttribute(&element, "xStart", by: dx, elementId: elId)
            try shiftAttribute(&element, "yStart", by: dy, elementId: elId)
            try shiftAttribute(&element, "xEnd", by: dx, elementId: elId)
            try shiftAttribute(&element, "yEnd", by: dy, elementId: elId)
        case "room", "polyline":
            for i in element.children.indices {
                if case .element(var pt) = element.children[i], pt.name == "point" {
                    try shiftAttribute(&pt, "x", by: dx, elementId: elId)
                    try shiftAttribute(&pt, "y", by: dy, elementId: elId)
                    element.children[i] = .element(pt)
                }
            }
        case "pieceOfFurniture", "doorOrWindow", "light", "shelfUnit", "label":
            try shiftAttribute(&element, "x", by: dx, elementId: elId)
            try shiftAttribute(&element, "y", by: dy, elementId: elId)
        case "furnitureGroup":
            if element.attribute("x") != nil {
                try shiftAttribute(&element, "x", by: dx, elementId: elId)
            }
            if element.attribute("y") != nil {
                try shiftAttribute(&element, "y", by: dy, elementId: elId)
            }
            for i in element.children.indices {
                if case .element(var child) = element.children[i], sh3dKindOrder(child.name) != nil {
                    try translateElement(&child, dx: dx, dy: dy)
                    element.children[i] = .element(child)
                }
            }
        default:
            break
        }
    }

    private static func shiftAttribute(
        _ element: inout XElement,
        _ attr: String,
        by delta: Double,
        elementId: String
    ) throws {
        guard let val = sh3dParseNumber(element.attribute(attr)), val.isFinite else {
            throw HomeError.badAttribute(elementId: elementId, attribute: attr)
        }
        element.setAttribute(attr, sh3dNumber(val + delta))
    }
}
