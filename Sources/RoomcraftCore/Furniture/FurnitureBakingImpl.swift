import Foundation

extension FurnitureBaking {
    static func placeImpl(
        _ recipe: FurnitureRecipe,
        in document: inout Sh3dDocument,
        x: Double,
        y: Double,
        angleDegrees: Double,
        elevation: Double,
        level: String?
    ) throws -> String {
        let box = try recipe.bounds()
        let width = box.max.x - box.min.x
        let height = box.max.y - box.min.y
        let depth = box.max.z - box.min.z

        let baked = try recipe.bake(mtlFileName: "model.mtl")
        let objData = Data(baked.obj.utf8)
        let mtlData = Data(baked.mtl.utf8)
        let bakedDigest = sha1Hex(objData)

        let bundleDir = document.addContentBundle([
            "model.obj": objData,
            "model.mtl": mtlData
        ])

        let pieceId = "pieceOfFurniture-\(UUID().uuidString.lowercased())"
        let angleRadians = angleDegrees * .pi / 180.0

        var attrs: [XAttribute] = [
            XAttribute("id", pieceId),
            XAttribute("name", recipe.name),
            XAttribute("model", "\(bundleDir)/model.obj"),
            XAttribute("x", sh3dNumber(x)),
            XAttribute("y", sh3dNumber(y)),
            XAttribute("elevation", sh3dNumber(elevation)),
            XAttribute("angle", sh3dNumber(angleRadians)),
            XAttribute("width", sh3dNumber(width)),
            XAttribute("depth", sh3dNumber(depth)),
            XAttribute("height", sh3dNumber(height)),
            XAttribute("movable", "true")
        ]
        if let level {
            attrs.append(XAttribute("level", level))
        }
        let pieceElement = XElement(name: "pieceOfFurniture", attributes: attrs)

        insertPieceElement(pieceElement, into: &document.home.root)

        try updateAppMeta(in: &document) { rootDict, piecesDict in
            let recipeObj = try encodeToJSONObject(recipe)
            piecesDict[pieceId] = [
                "recipe": recipeObj,
                "bundle": bundleDir,
                "bakedDigest": bakedDigest
            ]
            rootDict["formatVersion"] = 1
        }

        return pieceId
    }

    static func updateImpl(
        pieceId: String,
        recipe: FurnitureRecipe,
        in document: inout Sh3dDocument
    ) throws {
        var rootDict = try readAppMetaDict(document.appMeta)
        guard var piecesDict = rootDict["pieces"] as? [String: Any],
              var pieceMeta = piecesDict[pieceId] as? [String: Any],
              pieceMeta["recipe"] != nil else {
            throw FurnitureError.notARoomcraftPiece(pieceId)
        }
        let oldBundle = pieceMeta["bundle"] as? String

        let box = try recipe.bounds()
        let width = box.max.x - box.min.x
        let height = box.max.y - box.min.y
        let depth = box.max.z - box.min.z

        let baked = try recipe.bake(mtlFileName: "model.mtl")
        let objData = Data(baked.obj.utf8)
        let mtlData = Data(baked.mtl.utf8)
        let bakedDigest = sha1Hex(objData)

        let newBundle = document.addContentBundle([
            "model.obj": objData,
            "model.mtl": mtlData
        ])

        if let oldBundle, !oldBundle.isEmpty {
            document.archive.entries.removeAll { entry in
                entry.path == oldBundle || entry.path.hasPrefix("\(oldBundle)/")
            }
        }

        try document.home.updateElement(id: pieceId) { el in
            el.setAttribute("model", "\(newBundle)/model.obj")
            el.setAttribute("width", sh3dNumber(width))
            el.setAttribute("depth", sh3dNumber(depth))
            el.setAttribute("height", sh3dNumber(height))
        }

        pieceMeta["recipe"] = try encodeToJSONObject(recipe)
        pieceMeta["bundle"] = newBundle
        pieceMeta["bakedDigest"] = bakedDigest
        piecesDict[pieceId] = pieceMeta
        rootDict["pieces"] = piecesDict
        if rootDict["formatVersion"] == nil {
            rootDict["formatVersion"] = 1
        }
        document.appMeta = try JSONSerialization.data(withJSONObject: rootDict, options: [.sortedKeys])
    }

    static func recipeImpl(pieceId: String, in document: Sh3dDocument) throws -> FurnitureRecipe? {
        guard let data = document.appMeta else { return nil }
        let rootDict = try readAppMetaDict(data)
        guard let piecesDict = rootDict["pieces"] as? [String: Any],
              let pieceMeta = piecesDict[pieceId] as? [String: Any],
              let recipeObj = pieceMeta["recipe"] else {
            return nil
        }
        let recipeData = try JSONSerialization.data(withJSONObject: recipeObj)
        return try JSONDecoder().decode(FurnitureRecipe.self, from: recipeData)
    }
}

private func insertPieceElement(_ piece: XElement, into root: inout XElement) {
    let trailingNames: Set<String> = ["label", "dimensionLine"]
    if let idx = root.children.firstIndex(where: { node in
        if case .element(let el) = node {
            return trailingNames.contains(el.name)
        }
        return false
    }) {
        root.children.insert(.element(piece), at: idx)
    } else {
        root.children.append(.element(piece))
    }
}

private func sha1Hex(_ data: Data) -> String {
    sha1(data).map { String(format: "%02x", $0) }.joined()
}

private func encodeToJSONObject<T: Encodable>(_ value: T) throws -> Any {
    let data = try JSONEncoder().encode(value)
    return try JSONSerialization.jsonObject(with: data)
}

private func readAppMetaDict(_ data: Data?) throws -> [String: Any] {
    guard let data else {
        return ["formatVersion": 1, "pieces": [String: Any]()]
    }
    let obj = try JSONSerialization.jsonObject(with: data)
    guard let dict = obj as? [String: Any] else {
        throw CocoaError(.coderReadCorrupt)
    }
    return dict
}

private func updateAppMeta(
    in document: inout Sh3dDocument,
    _ mutate: (inout [String: Any], inout [String: Any]) throws -> Void
) throws {
    var rootDict = try readAppMetaDict(document.appMeta)
    var piecesDict = (rootDict["pieces"] as? [String: Any]) ?? [:]
    try mutate(&rootDict, &piecesDict)
    rootDict["pieces"] = piecesDict
    document.appMeta = try JSONSerialization.data(withJSONObject: rootDict, options: [.sortedKeys])
}
