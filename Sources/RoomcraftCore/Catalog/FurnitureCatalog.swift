import Foundation

/// Furniture catalog built by tools/catalog-build from the Sweet Home 3D libraries (index.json).
/// Every piece carries the Home.xml element that the real Sweet Home 3D writes when the piece is dropped in a plan
/// (`template`), so placing it in Roomcraft gives exactly what Sweet Home 3D would have saved.
public struct CatalogIndex: Codable, Sendable {
    public var formatVersion: Int
    public var source: String?
    public var libraries: [CatalogLibrary]
    public var pieces: [CatalogPiece]

    public init(formatVersion: Int = 1, source: String? = nil, libraries: [CatalogLibrary], pieces: [CatalogPiece]) {
        self.formatVersion = formatVersion
        self.source = source
        self.libraries = libraries
        self.pieces = pieces
    }

    public static func decode(_ data: Data) throws -> CatalogIndex {
        try JSONDecoder().decode(CatalogIndex.self, from: data)
    }
}

public struct CatalogLibrary: Codable, Sendable, Hashable, Identifiable {
    public var key: String
    public var name: String
    public var license: String
    public var count: Int
    public var bytes: Int
    public var bundled: Bool
    public var id: String { key }
}

public struct LocalizedText: Codable, Sendable, Hashable {
    public var fr: String
    public var en: String
    public init(fr: String, en: String) {
        self.fr = fr
        self.en = en
    }
}

public struct LocalizedTags: Codable, Sendable, Hashable {
    public var fr: [String]
    public var en: [String]
    public init(fr: [String], en: [String]) {
        self.fr = fr
        self.en = en
    }
}

public struct CatalogPiece: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case piece, doorOrWindow, light, staircase, shelfUnit
    }

    /// Sweet Home 3D catalog id (e.g. "eTeks#bed140x190"), stored as `catalogId` in Home.xml.
    public var id: String
    public var library: String
    /// File name (without .zip) of the package and of the icon.
    public var asset: String
    public var name: LocalizedText
    public var category: LocalizedText
    public var tags: LocalizedTags
    public var kind: Kind
    public var width: Double
    public var depth: Double
    public var height: Double
    public var elevation: Double
    public var creator: String
    public var license: String
    /// Milliseconds since 1970 (Java time), nil when the library does not give it.
    public var creationDate: Double?
    public var information: String?
    public var template: String
    /// True when the package ships inside the app (no download).
    public var bundled: Bool
    public var url: String?
    public var size: Int
    public var sha256: String
}

// MARK: - Search

public enum CatalogSearch {
    /// Lowercased, without accents, punctuation turned into spaces: "Canapé-lit" -> "canape lit".
    public static func normalize(_ text: String) -> String {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        var out = ""
        out.reserveCapacity(folded.count)
        var lastWasSpace = true
        for scalar in folded.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if !lastWasSpace {
                out.append(" ")
                lastWasSpace = true
            }
        }
        if out.hasSuffix(" ") { out.removeLast() }
        return out
    }

    /// French words that people type but that the catalogs spell differently (or only in English).
    /// Each query word is expanded with these words before matching.
    public static let synonyms: [String: [String]] = [
        "canape": ["sofa", "couch", "clic clac", "banquette", "settee"],
        "sofa": ["canape", "couch"],
        "fauteuil": ["armchair", "chair"],
        "chaise": ["chair"],
        "tabouret": ["stool"],
        "lit": ["bed", "couchette"],
        "armoire": ["wardrobe", "closet", "penderie", "placard"],
        "placard": ["cupboard", "cabinet", "wardrobe", "armoire"],
        "commode": ["chest", "dresser", "drawers"],
        "etagere": ["shelf", "shelves", "bookcase", "bibliotheque", "rack"],
        "bibliotheque": ["bookcase", "bookshelf", "etagere"],
        "bureau": ["desk", "office"],
        "table": ["desk"],
        "lampe": ["lamp", "light", "luminaire"],
        "luminaire": ["lamp", "light", "lampe", "suspension", "applique"],
        "lumiere": ["light", "lamp", "lampe"],
        "porte": ["door"],
        "fenetre": ["window"],
        "baie": ["window", "door", "patio"],
        "escalier": ["staircase", "stairs"],
        "frigo": ["fridge", "refrigerator", "refrigerateur"],
        "refrigerateur": ["fridge", "refrigerator", "frigo"],
        "four": ["oven"],
        "lave": ["washing", "dishwasher", "washer"],
        "evier": ["sink"],
        "lavabo": ["washbasin", "sink", "vasque"],
        "douche": ["shower"],
        "baignoire": ["bath", "bathtub"],
        "wc": ["toilet", "toilettes"],
        "toilettes": ["toilet", "wc"],
        "tele": ["tv", "television", "televiseur"],
        "television": ["tv", "tele"],
        "ordinateur": ["computer", "pc", "laptop"],
        "plante": ["plant", "tree", "flower"],
        "arbre": ["tree"],
        "tapis": ["carpet", "rug"],
        "rideau": ["curtain"],
        "miroir": ["mirror"],
        "cuisine": ["kitchen"],
        "salon": ["living"],
        "chambre": ["bedroom"],
        "radiateur": ["radiator", "heater"],
        "voiture": ["car", "vehicle"],
        "velo": ["bike", "bicycle"],
        "piano": ["piano"],
        "cheminee": ["fireplace"],
        "meuble": ["cabinet", "unit", "furniture"],
        "tiroir": ["drawer", "drawers"],
        "buffet": ["sideboard", "dresser"],
        "canap": ["sofa", "couch"]
    ]

    /// Score of a piece for a query (0 = no match). Every query word must match something.
    public static func score(_ piece: CatalogPiece, query: String) -> Int {
        score(CatalogSearchEntry(piece), words: words(of: query))
    }

    public static func words(of query: String) -> [String] {
        normalize(query).split(separator: " ").map(String.init)
    }

    static func score(_ entry: CatalogSearchEntry, words: [String]) -> Int {
        if words.isEmpty { return 1 }
        var total = 0
        for word in words {
            var best = 0
            let variants = [word] + (synonyms[word] ?? [])
            for (i, variant) in variants.enumerated() {
                let weight = i == 0 ? 1 : 2   // a synonym counts a bit less than the typed word
                var s = 0
                if entry.nameFr.hasPrefix(variant) || entry.nameEn.hasPrefix(variant) {
                    s = 100
                } else if containsWord(entry.nameFr, startingWith: variant)
                            || containsWord(entry.nameEn, startingWith: variant) {
                    s = 80
                } else if entry.nameFr.contains(variant) || entry.nameEn.contains(variant) {
                    s = 50
                } else if containsWord(entry.tags, startingWith: variant) {
                    s = 40
                } else if containsWord(entry.category, startingWith: variant) {
                    s = 30
                } else if containsWord(entry.creator, startingWith: variant) {
                    s = 20
                } else if variant.count >= 4, entry.tags.contains(variant) {
                    s = 10
                }
                best = max(best, s / weight)
            }
            if best == 0 { return 0 }
            total += best
        }
        return total
    }

    /// Pieces matching the query, best first (then by French name).
    public static func search(_ pieces: [CatalogPiece], query: String) -> [CatalogPiece] {
        CatalogSearchIndex(pieces).search(query)
    }

    private static func containsWord(_ text: String, startingWith prefix: String) -> Bool {
        if text.hasPrefix(prefix) { return true }
        return text.contains(" " + prefix)
    }
}

/// Normalized text of one piece, computed once.
struct CatalogSearchEntry: Sendable {
    let piece: CatalogPiece
    let nameFr: String
    let nameEn: String
    let tags: String
    let category: String
    let creator: String

    init(_ piece: CatalogPiece) {
        self.piece = piece
        nameFr = CatalogSearch.normalize(piece.name.fr)
        nameEn = CatalogSearch.normalize(piece.name.en)
        tags = CatalogSearch.normalize((piece.tags.fr + piece.tags.en).joined(separator: " "))
        category = CatalogSearch.normalize(piece.category.fr + " " + piece.category.en)
        creator = CatalogSearch.normalize(piece.creator)
    }
}

/// Search over a fixed list of pieces (the whole catalog), normalized once.
public struct CatalogSearchIndex: Sendable {
    let entries: [CatalogSearchEntry]

    public init(_ pieces: [CatalogPiece]) {
        entries = pieces.map(CatalogSearchEntry.init)
    }

    /// Matching pieces, best first, then by French name. Empty query: every piece by French name.
    public func search(_ query: String) -> [CatalogPiece] {
        let words = CatalogSearch.words(of: query)
        if words.isEmpty {
            return entries.map(\.piece).sorted {
                $0.name.fr.localizedStandardCompare($1.name.fr) == .orderedAscending
            }
        }
        return entries
            .map { ($0.piece, CatalogSearch.score($0, words: words)) }
            .filter { $0.1 > 0 }
            .sorted { a, b in
                if a.1 != b.1 { return a.1 > b.1 }
                return a.0.name.fr.localizedStandardCompare(b.0.name.fr) == .orderedAscending
            }
            .map(\.0)
    }
}
