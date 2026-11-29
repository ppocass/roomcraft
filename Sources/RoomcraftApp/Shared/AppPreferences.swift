#if os(macOS)
import SwiftUI

enum LengthUnit: String, CaseIterable, Codable, Sendable {
    case mm, cm, m
    var label: String { rawValue }
}

/// App settings (Réglages, Cmd-,), persisted in UserDefaults under "pref.<name>". Read by every window.
@MainActor
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()
    private let d = UserDefaults.standard

    @Published var unit: LengthUnit { didSet { d.set(unit.rawValue, forKey: "pref.unit") } }
    /// Magnetism on by default; Cmd held during a drag inverts it temporarily.
    @Published var magnetism: Bool { didSet { d.set(magnetism, forKey: "pref.magnetism") } }
    @Published var showGrid: Bool { didSet { d.set(showGrid, forKey: "pref.showGrid") } }
    /// Mouse wheel without modifier: false = scroll the plan (Cmd+wheel zooms), true = zoom.
    @Published var mouseWheelZooms: Bool { didSet { d.set(mouseWheelZooms, forKey: "pref.mouseWheelZooms") } }
    @Published var newWallThickness: Double { didSet { d.set(newWallThickness, forKey: "pref.newWallThickness") } }
    @Published var newWallHeight: Double { didSet { d.set(newWallHeight, forKey: "pref.newWallHeight") } }
    @Published var newWallBaseboards: Bool { didSet { d.set(newWallBaseboards, forKey: "pref.newWallBaseboards") } }
    @Published var baseboardHeight: Double { didSet { d.set(baseboardHeight, forKey: "pref.baseboardHeight") } }
    @Published var baseboardThickness: Double { didSet { d.set(baseboardThickness, forKey: "pref.baseboardThickness") } }
    @Published var baseboardColor: String { didSet { d.set(baseboardColor, forKey: "pref.baseboardColor") } }
    /// 3D aerial view orbits around the selection instead of the whole home.
    @Published var aerialCenteredOnSelection: Bool { didSet { d.set(aerialCenteredOnSelection, forKey: "pref.aerialCenteredOnSelection") } }
    @Published var orbitSensitivity: Double { didSet { d.set(orbitSensitivity, forKey: "pref.orbitSensitivity") } }
    @Published var walkSpeed: Double { didSet { d.set(walkSpeed, forKey: "pref.walkSpeed") } }
    @Published var mouseLookSensitivity: Double { didSet { d.set(mouseLookSensitivity, forKey: "pref.mouseLookSensitivity2") } }
    @Published var invertMouseLookY: Bool { didSet { d.set(invertMouseLookY, forKey: "pref.invertMouseLookY") } }
    /// Walk / visit (Minecraft creative style): sprint = Shift+forward or double-tap forward.
    @Published var walkSprintMultiplier: Double { didSet { d.set(walkSprintMultiplier, forKey: "pref.walkSprintMultiplier") } }
    /// Double-tap Space toggles flying; while flying Space = up, Control = down.
    @Published var flyEnabled: Bool { didSet { d.set(flyEnabled, forKey: "pref.flyEnabled") } }
    @Published var flySpeed: Double { didSet { d.set(flySpeed, forKey: "pref.flySpeed") } }
    /// Max height (cm) walked up without jumping (bed edge, step).
    @Published var stepHeight: Double { didSet { d.set(stepHeight, forKey: "pref.stepHeight") } }
    @Published var jumpHeight: Double { didSet { d.set(jumpHeight, forKey: "pref.jumpHeight") } }
    /// Max delay between two presses for a double tap (ms).
    @Published var doubleTapMilliseconds: Double { didSet { d.set(doubleTapMilliseconds, forKey: "pref.doubleTapMilliseconds") } }
    /// Trackpad two-finger swipe in the 3D aerial/top/front views: "zoom" (default, toward the cursor) or "orbit".
    @Published var trackpadTwoFinger3D: String { didSet { d.set(trackpadTwoFinger3D, forKey: "pref.trackpadTwoFinger3D") } }
    /// Trackpad two-finger swipe in the 2D plan: "pan" (default) or "zoom".
    @Published var trackpadTwoFinger2D: String { didSet { d.set(trackpadTwoFinger2D, forKey: "pref.trackpadTwoFinger2D") } }
    @Published var zoomSensitivity: Double { didSet { d.set(zoomSensitivity, forKey: "pref.zoomSensitivity") } }
    /// 0 = off, else minutes between automatic saves of modified documents that have a file.
    @Published var autosaveMinutes: Int { didSet { d.set(autosaveMinutes, forKey: "pref.autosaveMinutes") } }

    private init() {
        let ud = UserDefaults.standard
        let double: (String, Double) -> Double = { k, v in ud.object(forKey: "pref." + k) as? Double ?? v }
        let bool: (String, Bool) -> Bool = { k, v in ud.object(forKey: "pref." + k) as? Bool ?? v }
        unit = LengthUnit(rawValue: ud.string(forKey: "pref.unit") ?? "") ?? .cm
        magnetism = bool("magnetism", true)
        showGrid = bool("showGrid", true)
        mouseWheelZooms = bool("mouseWheelZooms", false)
        newWallThickness = double("newWallThickness", 10)
        newWallHeight = double("newWallHeight", 250)
        newWallBaseboards = bool("newWallBaseboards", false)
        baseboardHeight = double("baseboardHeight", 8)
        baseboardThickness = double("baseboardThickness", 1)
        baseboardColor = ud.string(forKey: "pref.baseboardColor") ?? "#FFFFFF"
        aerialCenteredOnSelection = bool("aerialCenteredOnSelection", false)
        orbitSensitivity = double("orbitSensitivity", 1)
        walkSpeed = double("walkSpeed", 140)
        mouseLookSensitivity = double("mouseLookSensitivity2", 0.45)
        invertMouseLookY = bool("invertMouseLookY", false)
        walkSprintMultiplier = double("walkSprintMultiplier", 1.8)
        flyEnabled = bool("flyEnabled", true)
        flySpeed = double("flySpeed", 300)
        stepHeight = double("stepHeight", 45)
        jumpHeight = double("jumpHeight", 110)
        doubleTapMilliseconds = double("doubleTapMilliseconds", 300)
        trackpadTwoFinger3D = ud.string(forKey: "pref.trackpadTwoFinger3D") ?? "zoom"
        trackpadTwoFinger2D = ud.string(forKey: "pref.trackpadTwoFinger2D") ?? "pan"
        zoomSensitivity = double("zoomSensitivity", 1)
        autosaveMinutes = ud.object(forKey: "pref.autosaveMinutes") as? Int ?? 0
    }

    /// "123,4 cm" / "1234 mm" / "1,234 m" (French decimal comma).
    func format(_ cm: Double) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR")
        switch unit {
        case .mm: f.maximumFractionDigits = 0; return (f.string(from: NSNumber(value: cm * 10)) ?? "") + " mm"
        case .cm: f.maximumFractionDigits = 1; return (f.string(from: NSNumber(value: cm)) ?? "") + " cm"
        case .m: f.maximumFractionDigits = 3; return (f.string(from: NSNumber(value: cm / 100)) ?? "") + " m"
        }
    }
}
#endif
