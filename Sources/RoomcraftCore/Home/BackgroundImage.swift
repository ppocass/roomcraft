import Foundation

/// Background image of the plan (a scanned plan to trace walls over), same Home.xml form as Sweet Home 3D:
/// `<backgroundImage image='entry' scaleDistance='500.0' scaleDistanceXStart='10.0' scaleDistanceYStart='20.0'
///  scaleDistanceXEnd='110.0' scaleDistanceYEnd='20.0' xOrigin='30.0' yOrigin='40.0' visible='false'/>`
/// in `<home>` (after `<environment>`) or as first child of a `<level>`. Scale points are in image pixels,
/// scaleDistance and origin in cm; the image's top-left pixel is at plan point (-xOrigin, -yOrigin).
/// Checked against Sweet Home 3D 7.5 (oracle make-background, 01/12/2026).
public struct PlanBackgroundImage: Equatable, Sendable {
    public var image: String
    public var scaleDistance: Double
    public var start: PlanPoint
    public var end: PlanPoint
    public var xOrigin: Double
    public var yOrigin: Double
    public var visible: Bool

    public init(image: String, scaleDistance: Double, start: PlanPoint, end: PlanPoint,
                xOrigin: Double = 0, yOrigin: Double = 0, visible: Bool = true) {
        self.image = image
        self.scaleDistance = scaleDistance
        self.start = start
        self.end = end
        self.xOrigin = xOrigin
        self.yOrigin = yOrigin
        self.visible = visible
    }

    /// Centimeters per image pixel.
    public var scale: Double {
        let px = hypot(end.x - start.x, end.y - start.y)
        return px > 0 ? scaleDistance / px : 1
    }

    /// Rectangle covered by the image on the plan (cm), for an image of `pixelWidth` x `pixelHeight`.
    public func planRect(pixelWidth: Double, pixelHeight: Double) -> (x: Double, y: Double, width: Double, height: Double) {
        (-xOrigin, -yOrigin, pixelWidth * scale, pixelHeight * scale)
    }

    init?(_ el: XElement) {
        guard el.name == "backgroundImage", let image = el.attribute("image") else { return nil }
        func n(_ key: String) -> Double { Double(el.attribute(key) ?? "") ?? 0 }
        self.init(
            image: image,
            scaleDistance: n("scaleDistance"),
            start: PlanPoint(x: n("scaleDistanceXStart"), y: n("scaleDistanceYStart")),
            end: PlanPoint(x: n("scaleDistanceXEnd"), y: n("scaleDistanceYEnd")),
            xOrigin: n("xOrigin"),
            yOrigin: n("yOrigin"),
            visible: el.attribute("visible") != "false"
        )
    }

    var element: XElement {
        var attrs = [
            XAttribute("image", image),
            XAttribute("scaleDistance", sh3dNumber(scaleDistance)),
            XAttribute("scaleDistanceXStart", sh3dNumber(start.x)),
            XAttribute("scaleDistanceYStart", sh3dNumber(start.y)),
            XAttribute("scaleDistanceXEnd", sh3dNumber(end.x)),
            XAttribute("scaleDistanceYEnd", sh3dNumber(end.y))
        ]
        if xOrigin != 0 { attrs.append(XAttribute("xOrigin", sh3dNumber(xOrigin))) }
        if yOrigin != 0 { attrs.append(XAttribute("yOrigin", sh3dNumber(yOrigin))) }
        if !visible { attrs.append(XAttribute("visible", "false")) }
        return XElement(name: "backgroundImage", attributes: attrs)
    }
}

public enum BackgroundImageError: Error, LocalizedError, Equatable, Sendable {
    case unknownLevel(String)
    case noImage
    case badScale

    public var errorDescription: String? {
        switch self {
        case .unknownLevel(let id): return "Niveau introuvable : \(id)"
        case .noImage: return "Il n'y a pas d'image de fond."
        case .badScale: return "Mise à l'échelle impossible : les deux points sont confondus ou la longueur est nulle."
        }
    }
}

extension PlanBackgroundImage {
    /// Background image shown on the plan for this level: the level's own image, else the home's (like SH3D).
    public static func find(in home: XDocument, level: String?) -> PlanBackgroundImage? {
        if let level,
           let el = home.root.childElements.first(where: { $0.name == "level" && $0.attribute("id") == level }),
           let own = el.childElements.first(where: { $0.name == "backgroundImage" }) {
            return PlanBackgroundImage(own)
        }
        return home.root.childElements.first(where: { $0.name == "backgroundImage" }).flatMap(PlanBackgroundImage.init)
    }
}

extension Sh3dDocument {
    /// Background image shown on the plan for this level: the level's own image, else the home's (like SH3D).
    public func backgroundImage(level: String?) -> PlanBackgroundImage? {
        PlanBackgroundImage.find(in: home, level: level)
    }

    /// Sets (or replaces) the background image of the home (level nil) or of a level.
    /// `image.image` is ignored: the picture is stored as a new content entry.
    public mutating func setBackgroundImage(_ data: Data, fileName: String, _ image: PlanBackgroundImage,
                                            level: String?) throws {
        guard image.scaleDistance > 0, image.start != image.end else { throw BackgroundImageError.badScale }
        var spec = image
        let safeName = fileName.replacingOccurrences(of: "/", with: "-")
        spec.image = "\(addContentBundle([safeName.isEmpty ? "background" : safeName: data]))/\(safeName.isEmpty ? "background" : safeName)"
        try updateBackgroundElement(level: level) { _ in spec.element }
    }

    public mutating func setBackgroundImageVisible(_ visible: Bool, level: String?) throws {
        guard var current = ownBackgroundImage(level: level) else { throw BackgroundImageError.noImage }
        current.visible = visible
        try updateBackgroundElement(level: level) { _ in current.element }
    }

    public mutating func removeBackgroundImage(level: String?) throws {
        guard ownBackgroundImage(level: level) != nil else { throw BackgroundImageError.noImage }
        try updateBackgroundElement(level: level) { _ in nil }
    }

    /// The image stored exactly at this place (level element, or home when level is nil).
    public func ownBackgroundImage(level: String?) -> PlanBackgroundImage? {
        let parent: XElement?
        if let level { parent = Self.levelElement(level, in: home.root) } else { parent = home.root }
        return parent?.childElements.first(where: { $0.name == "backgroundImage" }).flatMap(PlanBackgroundImage.init)
    }

    private mutating func updateBackgroundElement(level: String?, _ make: (XElement?) -> XElement?) throws {
        if let level {
            guard let index = home.root.children.firstIndex(where: {
                if case .element(let el) = $0 { return el.name == "level" && el.attribute("id") == level }
                return false
            }), case .element(var levelEl) = home.root.children[index] else {
                throw BackgroundImageError.unknownLevel(level)
            }
            Self.replaceBackground(in: &levelEl, make: make, insertAt: 0)
            home.root.children[index] = .element(levelEl)
        } else {
            var root = home.root
            // After <property>, <furnitureVisibleProperty> and <environment>, like HomeXMLExporter.
            let leading: Set<String> = ["property", "furnitureVisibleProperty", "environment"]
            var insertAt = 0
            for (i, node) in root.children.enumerated() {
                if case .element(let el) = node, leading.contains(el.name) { insertAt = i + 1 }
            }
            Self.replaceBackground(in: &root, make: make, insertAt: insertAt)
            home.root = root
        }
    }

    private static func replaceBackground(in parent: inout XElement, make: (XElement?) -> XElement?, insertAt: Int) {
        if let i = parent.children.firstIndex(where: {
            if case .element(let el) = $0 { return el.name == "backgroundImage" }
            return false
        }) {
            guard case .element(let old) = parent.children[i] else { return }
            if let new = make(old) {
                parent.children[i] = .element(new)
            } else {
                parent.children.remove(at: i)
            }
        } else if let new = make(nil) {
            parent.children.insert(.element(new), at: min(insertAt, parent.children.count))
        }
    }

    private static func levelElement(_ id: String, in root: XElement) -> XElement? {
        root.childElements.first { $0.name == "level" && $0.attribute("id") == id }
    }
}
