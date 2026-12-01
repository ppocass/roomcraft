import Foundation

/// Files of one catalog piece, as packed by tools/catalog-build: model/... (OBJ + MTL + textures), icon.png,
/// planIcon.png (optional).
public struct CatalogPackage: Sendable, Equatable {
    public var modelFiles: [String: Data]
    public var icon: Data?
    public var planIcon: Data?

    public init(modelFiles: [String: Data], icon: Data? = nil, planIcon: Data? = nil) {
        self.modelFiles = modelFiles
        self.icon = icon
        self.planIcon = planIcon
    }

    public static func read(_ data: Data) throws -> CatalogPackage {
        let archive = try Sh3dArchive.read(data: data)
        var package = CatalogPackage(modelFiles: [:])
        for entry in archive.entries where !entry.path.hasSuffix("/") {
            if entry.path.hasPrefix("model/") {
                package.modelFiles[String(entry.path.dropFirst("model/".count))] = entry.data
            } else if entry.path == "icon.png" {
                package.icon = entry.data
            } else if entry.path == "planIcon.png" {
                package.planIcon = entry.data
            }
        }
        if package.modelFiles.isEmpty {
            throw CatalogError.badPackage("aucun modèle 3D dans le paquet")
        }
        return package
    }
}

public enum CatalogError: Error, LocalizedError, Equatable, Sendable {
    case badPackage(String)
    case badTemplate(String)

    public var errorDescription: String? {
        switch self {
        case .badPackage(let why): return "Paquet de meuble illisible : \(why)"
        case .badTemplate(let id): return "Modèle de meuble invalide dans le catalogue : \(id)"
        }
    }
}

extension Sh3dDocument {
    /// Adds a catalog piece to the plan, like a drop from the Sweet Home 3D catalog.
    /// - x, y: center in cm; angle in radians; depth overrides the catalog depth (door fitted to a wall);
    ///   level: Home.xml level id (nil when the home has no level).
    /// When the same catalog piece is already in the home with its model, the model and icon are shared
    /// instead of being copied again into the file. Returns the new element id.
    @discardableResult
    public mutating func placeCatalogPiece(
        _ piece: CatalogPiece,
        package: CatalogPackage,
        x: Double,
        y: Double,
        angle: Double = 0,
        depth: Double? = nil,
        level: String?
    ) throws -> String {
        guard x.isFinite, y.isFinite, angle.isFinite else { throw CatalogError.badTemplate(piece.id) }
        var xml = piece.template
        xml = xml.replacingOccurrences(of: "{{ID}}", with: "catalog-template")
        xml = xml.replacingOccurrences(of: "{{X}}", with: sh3dNumber(x))
        xml = xml.replacingOccurrences(of: "{{Y}}", with: sh3dNumber(y))
        guard let parsed = try? XMLCodec.parse(Data(xml.utf8)) else { throw CatalogError.badTemplate(piece.id) }
        var element = parsed.root
        guard XDocument.sh3dKindOrder(element.name) != nil,
              let modelTemplate = element.attribute("model"),
              modelTemplate.hasPrefix("{{MODEL}}/") else {
            throw CatalogError.badTemplate(piece.id)
        }
        let mainFile = String(modelTemplate.dropFirst("{{MODEL}}/".count))

        if let shared = Self.existingContent(catalogId: piece.id, in: home.root, archive: archive) {
            element.setAttribute("model", shared.model)
            element.setAttribute("icon", shared.icon)
            element.setAttribute("planIcon", shared.planIcon)
        } else {
            guard package.modelFiles[mainFile] != nil else {
                throw CatalogError.badPackage("fichier \(mainFile) absent")
            }
            let modelDir = addContentBundle(package.modelFiles)
            element.setAttribute("model", "\(modelDir)/\(mainFile)")
            if let icon = package.icon {
                element.setAttribute("icon", "\(addContentBundle(["icon.png": icon]))/icon.png")
            } else {
                element.setAttribute("icon", nil)
            }
            if let planIcon = package.planIcon, element.attribute("planIcon") != nil {
                element.setAttribute("planIcon", "\(addContentBundle(["planIcon.png": planIcon]))/planIcon.png")
            } else {
                element.setAttribute("planIcon", nil)
            }
        }

        if angle != 0 {
            element.setAttribute("angle", sh3dNumber(Self.normalizedAngle(angle)))
        }
        if let depth, depth.isFinite, depth > 0 {
            element.setAttribute("depth", sh3dNumber(depth))
        }

        let ids = try home.copyAndInsertElements(
            [element], dx: 0, dy: 0, replaceLevel: level, shouldReplaceLevel: level != nil
        )
        guard let id = ids.first else { throw CatalogError.badTemplate(piece.id) }
        return id
    }

    /// Catalog ids of the pieces already in the home (any depth, groups included).
    public var catalogIdsInHome: Set<String> {
        var out = Set<String>()
        func walk(_ el: XElement) {
            if let cid = el.attribute("catalogId") { out.insert(cid) }
            for child in el.childElements { walk(child) }
        }
        walk(home.root)
        return out
    }

    private static func normalizedAngle(_ angle: Double) -> Double {
        let twoPi = 2.0 * Double.pi
        var a = angle.truncatingRemainder(dividingBy: twoPi)
        if a < 0 { a += twoPi }
        return a
    }

    private static func existingContent(
        catalogId: String, in root: XElement, archive: Sh3dArchive
    ) -> (model: String, icon: String?, planIcon: String?)? {
        for child in root.childElements {
            if child.attribute("catalogId") == catalogId,
               let model = child.attribute("model"), archive[model] != nil {
                let icon = child.attribute("icon").flatMap { archive[$0] != nil ? $0 : nil }
                let planIcon = child.attribute("planIcon").flatMap { archive[$0] != nil ? $0 : nil }
                return (model, icon, planIcon)
            }
            if child.name == "furnitureGroup",
               let found = existingContent(catalogId: catalogId, in: child, archive: archive) {
                return found
            }
        }
        return nil
    }
}

extension HomePiece {
    /// Builds a piece that is not in a document (previews such as the ghost of a catalog drag).
    public init(previewId: String, kind: HomePieceKind, name: String?, x: Double, y: Double, angle: Double,
                width: Double, depth: Double, height: Double, elevation: Double = 0, level: String? = nil) {
        self.init(id: previewId, kind: kind, level: level, name: name, x: x, y: y, elevation: elevation,
                  angle: angle, width: width, depth: depth, height: height, model: nil, color: nil,
                  visible: true, modelMirrored: false, groupPath: [])
    }
}

extension CatalogPiece {
    /// Kind of the Home.xml element this piece becomes.
    public var homeKind: HomePieceKind {
        switch kind {
        case .doorOrWindow: return .doorOrWindow
        case .light: return .light
        case .shelfUnit: return .shelfUnit
        case .piece, .staircase: return .furniture
        }
    }
}
