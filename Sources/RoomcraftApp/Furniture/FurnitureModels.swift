#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

enum FurniturePartRole: String, CaseIterable, Identifiable {
    case body = "body"
    case facade = "facade"
    case handle = "handle"
    case top = "top"
    case shelf = "shelf"
    case leg = "leg"
    case back = "back"
    case door = "door"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .body: return "Corps"
        case .facade: return "Façade"
        case .handle: return "Poignée"
        case .top: return "Plateau"
        case .shelf: return "Étagère"
        case .leg: return "Pied"
        case .back: return "Fond"
        case .door: return "Porte"
        }
    }

    static func displayLabel(for rawRole: String) -> String {
        FurniturePartRole(rawValue: rawRole)?.label ?? rawRole
    }
}

enum FurnitureLocalization {
    static func message(for error: Error, recipe: FurnitureRecipe? = nil) -> String {
        if let furnitureError = error as? FurnitureError {
            switch furnitureError {
            case .empty:
                return "Le meuble ne contient aucune pièce."
            case .badDimension(let partId):
                let name = recipe?.parts.first(where: { $0.id == partId })?.name ?? partId
                return "Dimensions invalides pour la pièce « \(name) » (valeurs > 0 requises, au moins 3 segments pour un cylindre)."
            case .badColor(let partId):
                let name = recipe?.parts.first(where: { $0.id == partId })?.name ?? partId
                return "Couleur invalide pour la pièce « \(name) »."
            case .duplicatePartId(let partId):
                return "Identifiant de pièce en double : \(partId)."
            case .notARoomcraftPiece:
                return "Ce meuble ne vient pas de Roomcraft (modèle importé) : il ne peut pas être modifié ici."
            }
        }
        return "Erreur : \(error.localizedDescription)"
    }
}

enum FurnitureColor {
    static func nsColor(from hex: String) -> NSColor {
        var cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("#") {
            cleaned.removeFirst()
        }
        guard cleaned.count == 6, let rgb = UInt32(cleaned, radix: 16) else {
            return NSColor(calibratedWhite: 0.75, alpha: 1.0)
        }
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
    }

    static func color(from hex: String) -> Color {
        Color(nsColor: nsColor(from: hex))
    }

    static func hexString(from color: Color) -> String {
        let ns = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
        let r = max(0, min(255, Int((ns.redComponent * 255.0).rounded())))
        let g = max(0, min(255, Int((ns.greenComponent * 255.0).rounded())))
        let b = max(0, min(255, Int((ns.blueComponent * 255.0).rounded())))
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

enum FurnitureNumberFormat {
    static func formatCm(_ value: Double, inMillimeters: Bool) -> String {
        let displayValue = inMillimeters ? value * 10.0 : value
        return String(format: "%.1f", displayValue).replacingOccurrences(of: ".", with: ",")
    }

    static func parseCm(_ text: String, inMillimeters: Bool) -> Double? {
        let normalized = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard !normalized.isEmpty, let parsed = Double(normalized), parsed.isFinite else {
            return nil
        }
        return inMillimeters ? (parsed / 10.0) : parsed
    }

    static func formatDimensionHeader(min: Vec3, max: Vec3) -> String {
        let l = formatCm(max.x - min.x, inMillimeters: false)
        let h = formatCm(max.y - min.y, inMillimeters: false)
        let p = formatCm(max.z - min.z, inMillimeters: false)
        return "L \(l) × H \(h) × P \(p) cm"
    }
}

enum FurniturePlacement {
    static func targetPosition(snapshot: HomeSnapshot, selection: Set<String>) -> (x: Double, y: Double, level: String?) {
        if let selectedRoom = snapshot.rooms.first(where: { selection.contains($0.id) }),
           !selectedRoom.points.isEmpty {
            let c = centroid(of: selectedRoom.points)
            return (c.x, c.y, selectedRoom.level)
        }

        let wallPoints = snapshot.walls.flatMap { [$0.start, $0.end] }
        if let first = wallPoints.first {
            var minX = first.x
            var maxX = first.x
            var minY = first.y
            var maxY = first.y
            for p in wallPoints.dropFirst() {
                minX = Swift.min(minX, p.x)
                maxX = Swift.max(maxX, p.x)
                minY = Swift.min(minY, p.y)
                maxY = Swift.max(maxY, p.y)
            }
            return ((minX + maxX) * 0.5, (minY + maxY) * 0.5, nil)
        }

        return (0, 0, nil)
    }

    static func centroid(of points: [PlanPoint]) -> PlanPoint {
        guard points.count >= 3 else {
            let count = Double(Swift.max(1, points.count))
            let sx = points.reduce(0.0) { $0 + $1.x }
            let sy = points.reduce(0.0) { $0 + $1.y }
            return PlanPoint(x: sx / count, y: sy / count)
        }

        let signedArea = Polygon2D.signedArea(points)
        guard abs(signedArea) > 1e-6 else {
            let count = Double(points.count)
            let sx = points.reduce(0.0) { $0 + $1.x }
            let sy = points.reduce(0.0) { $0 + $1.y }
            return PlanPoint(x: sx / count, y: sy / count)
        }

        var cx = 0.0
        var cy = 0.0
        for i in points.indices {
            let p0 = points[i]
            let p1 = points[(i + 1) % points.count]
            let cross = p0.x * p1.y - p1.x * p0.y
            cx += (p0.x + p1.x) * cross
            cy += (p0.y + p1.y) * cross
        }
        let factor = 1.0 / (6.0 * signedArea)
        return PlanPoint(x: cx * factor, y: cy * factor)
    }
}

final class SendableBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ value: T) {
        self.storage = value
    }

    func set(_ value: T) {
        lock.lock()
        storage = value
        lock.unlock()
    }

    func get() -> T {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}

extension HomeStore {
    @discardableResult
    func applyDocumentResult<T: Sendable>(
        _ label: String,
        _ change: @escaping @Sendable (inout Sh3dDocument) throws -> T
    ) async throws -> T {
        let box = SendableBox<T?>(nil)
        _ = try await session.applyDocument(label) { doc in
            let result = try change(&doc)
            box.set(result)
        }
        guard let value = box.get() else {
            throw CancellationError()
        }
        return value
    }
}
#endif
