import Foundation

/// Point of the 2D plan, in centimeters, Sweet Home 3D convention (x to the right, y downward on screen).
/// 3D convention used by Geometry: (planX, elevation, planY), centimeters, Y up.
public struct PlanPoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// Number format used in Home.xml, same as Java Float.toString in practice: "200.0", "1.5707964".
public func sh3dNumber(_ value: Double) -> String {
    let f = Float(value)
    let s = "\(f)"
    return s == "-0.0" ? "0.0" : s
}

/// Parses a Home.xml number attribute ("200.0", "1.5707964", "1E-4").
public func sh3dParseNumber(_ s: String?) -> Double? {
    guard let s, let v = Double(s.trimmingCharacters(in: .whitespaces)) else { return nil }
    return v
}
