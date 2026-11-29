#if os(macOS)
import AppKit
import SwiftUI

/// Réglages window (Cmd-,), organized by tabs and bound to AppPreferences.shared.
struct PreferencesView: View {
    @ObservedObject var prefs = AppPreferences.shared

    var body: some View {
        TabView {
            GeneralPreferencesTab(prefs: prefs)
                .tabItem { Label("Général", systemImage: "gearshape") }

            PlanPreferencesTab(prefs: prefs)
                .tabItem { Label("Plan", systemImage: "square.grid.2x2") }

            WallsPreferencesTab(prefs: prefs)
                .tabItem { Label("Nouveaux murs", systemImage: "square.split.2x2") }

            ThreeDPreferencesTab(prefs: prefs)
                .tabItem { Label("3D", systemImage: "cube") }

            WalkPreferencesTab(prefs: prefs)
                .tabItem { Label("Promenade", systemImage: "figure.walk") }
        }
        .padding(16)
        .frame(width: 520)
    }
}

private struct GeneralPreferencesTab: View {
    @ObservedObject var prefs: AppPreferences

    var body: some View {
        Form {
            Picker("Unité de longueur", selection: $prefs.unit) {
                ForEach(LengthUnit.allCases, id: \.self) { unit in
                    Text(unit.label).tag(unit)
                }
            }
            .pickerStyle(.segmented)

            Picker("Sauvegarde automatique", selection: $prefs.autosaveMinutes) {
                Text("Désactivée").tag(0)
                Text("Toutes les 1 minute").tag(1)
                Text("Toutes les 5 minutes").tag(5)
                Text("Toutes les 10 minutes").tag(10)
            }
        }
        .formStyle(.grouped)
    }
}

private struct PlanPreferencesTab: View {
    @ObservedObject var prefs: AppPreferences

    var body: some View {
        Form {
            Section {
                Toggle("Magnétisme", isOn: $prefs.magnetism)
                Text("Maintenir Cmd pendant un déplacement inverse le magnétisme.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Afficher la grille", isOn: $prefs.showGrid)

                Picker("Molette de la souris", selection: $prefs.mouseWheelZooms) {
                    Text("Défiler").tag(false)
                    Text("Zoomer").tag(true)
                }
                .pickerStyle(.segmented)

                Picker("Trackpad (deux doigts)", selection: $prefs.trackpadTwoFinger2D) {
                    Text("Déplacer").tag("pan")
                    Text("Zoomer").tag("zoom")
                }
                .pickerStyle(.segmented)

                MultiplierSliderRow(title: "Sensibilité du zoom", value: $prefs.zoomSensitivity, range: 0.2...3.0)
            }
        }
        .formStyle(.grouped)
    }
}

private struct WallsPreferencesTab: View {
    @ObservedObject var prefs: AppPreferences

    private var baseboardColorBinding: Binding<Color> {
        Binding(
            get: { colorFromHex(prefs.baseboardColor) },
            set: { newColor in
                prefs.baseboardColor = hexFromColor(newColor)
            }
        )
    }

    var body: some View {
        Form {
            Section("Dimensions par défaut") {
                LengthPreferenceRow(
                    title: "Épaisseur",
                    cmValue: $prefs.newWallThickness,
                    range: 1...200,
                    stepCm: 1,
                    prefs: prefs
                )
                LengthPreferenceRow(
                    title: "Hauteur",
                    cmValue: $prefs.newWallHeight,
                    range: 10...1000,
                    stepCm: 5,
                    prefs: prefs
                )
            }

            Section("Plinthes par défaut") {
                Toggle("Ajouter des plinthes par défaut", isOn: $prefs.newWallBaseboards)

                LengthPreferenceRow(
                    title: "Hauteur",
                    cmValue: $prefs.baseboardHeight,
                    range: 1...100,
                    stepCm: 0.5,
                    prefs: prefs
                )
                .disabled(!prefs.newWallBaseboards)

                LengthPreferenceRow(
                    title: "Épaisseur",
                    cmValue: $prefs.baseboardThickness,
                    range: 0.2...20,
                    stepCm: 0.5,
                    prefs: prefs
                )
                .disabled(!prefs.newWallBaseboards)

                ColorPicker("Couleur", selection: baseboardColorBinding, supportsOpacity: false)
                    .disabled(!prefs.newWallBaseboards)
            }
        }
        .formStyle(.grouped)
    }

    private func colorFromHex(_ hex: String) -> Color {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard let value = UInt64(cleaned, radix: 16) else {
            return .white
        }
        let rgb = UInt32(value & 0xFFFFFF)
        let r = Double((rgb >> 16) & 0xFF) / 255.0
        let g = Double((rgb >> 8) & 0xFF) / 255.0
        let b = Double(rgb & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    private func hexFromColor(_ color: Color) -> String {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? .white
        let r = Int((max(0.0, min(1.0, nsColor.redComponent)) * 255.0).rounded())
        let g = Int((max(0.0, min(1.0, nsColor.greenComponent)) * 255.0).rounded())
        let b = Int((max(0.0, min(1.0, nsColor.blueComponent)) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}

private struct LengthPreferenceRow: View {
    let title: String
    @Binding var cmValue: Double
    let range: ClosedRange<Double>
    let stepCm: Double
    @ObservedObject var prefs: AppPreferences

    private var unitScale: Double {
        switch prefs.unit {
        case .mm: return 10.0
        case .cm: return 1.0
        case .m: return 0.01
        }
    }

    private var displayBinding: Binding<Double> {
        Binding(
            get: { cmValue * unitScale },
            set: { newDisplay in
                let rawCm = newDisplay / unitScale
                cmValue = min(range.upperBound, max(range.lowerBound, rawCm))
            }
        )
    }

    private var formatter: NumberFormatter {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 0
        switch prefs.unit {
        case .mm: f.maximumFractionDigits = 0
        case .cm: f.maximumFractionDigits = 1
        case .m: f.maximumFractionDigits = 3
        }
        return f
    }

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 8) {
                TextField(title, value: displayBinding, formatter: formatter)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 82)
                    .multilineTextAlignment(.trailing)

                Stepper(
                    "",
                    value: Binding(
                        get: { cmValue },
                        set: { cmValue = min(range.upperBound, max(range.lowerBound, $0)) }
                    ),
                    in: range,
                    step: stepCm
                )
                .labelsHidden()

                Text(prefs.format(cmValue))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .frame(minWidth: 72, alignment: .trailing)
            }
        }
    }
}

private struct ThreeDPreferencesTab: View {
    @ObservedObject var prefs: AppPreferences

    var body: some View {
        Form {
            Toggle("Vue aérienne centrée sur la sélection", isOn: $prefs.aerialCenteredOnSelection)

            Picker("Trackpad (deux doigts)", selection: $prefs.trackpadTwoFinger3D) {
                Text("Zoomer vers le curseur").tag("zoom")
                Text("Tourner").tag("orbit")
            }
            .pickerStyle(.segmented)

            MultiplierSliderRow(title: "Sensibilité de rotation", value: $prefs.orbitSensitivity, range: 0.2...3.0)
            MultiplierSliderRow(title: "Sensibilité du zoom", value: $prefs.zoomSensitivity, range: 0.2...3.0)
        }
        .formStyle(.grouped)
    }
}

private struct WalkPreferencesTab: View {
    @ObservedObject var prefs: AppPreferences

    var body: some View {
        Form {
            Section("Déplacement") {
                LabeledContent("Vitesse") {
                    HStack(spacing: 10) {
                        Slider(value: $prefs.walkSpeed, in: 40...400, step: 10)
                            .frame(width: 180)
                        Text("\(prefs.format(prefs.walkSpeed))/s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 78, alignment: .trailing)
                    }
                }

                MultiplierSliderRow(title: "Sprint (Maj)", value: $prefs.walkSprintMultiplier, range: 1.0...4.0)
                MultiplierSliderRow(title: "Sensibilité souris", value: $prefs.mouseLookSensitivity, range: 0.2...3.0)
                Toggle("Inverser l'axe vertical", isOn: $prefs.invertMouseLookY)
            }

            Section("Vol et franchissement") {
                Toggle("Autoriser le vol (double Espace)", isOn: $prefs.flyEnabled)

                LabeledContent("Vitesse de vol") {
                    HStack(spacing: 10) {
                        Slider(value: $prefs.flySpeed, in: 60...800, step: 20)
                            .frame(width: 180)
                        Text("\(prefs.format(prefs.flySpeed))/s")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 78, alignment: .trailing)
                    }
                }
                .disabled(!prefs.flyEnabled)

                LengthPreferenceRow(
                    title: "Hauteur franchissable",
                    cmValue: $prefs.stepHeight,
                    range: 0...100,
                    stepCm: 5,
                    prefs: prefs
                )

                LengthPreferenceRow(
                    title: "Hauteur de saut",
                    cmValue: $prefs.jumpHeight,
                    range: 20...300,
                    stepCm: 10,
                    prefs: prefs
                )

                LabeledContent("Délai double-appui") {
                    HStack(spacing: 10) {
                        Slider(value: $prefs.doubleTapMilliseconds, in: 150...600, step: 25)
                            .frame(width: 180)
                        Text("\(Int(prefs.doubleTapMilliseconds.rounded())) ms")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 60, alignment: .trailing)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct MultiplierSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: $value, in: range, step: 0.1)
                    .frame(width: 180)
                Text(formatMultiplier(value))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .trailing)
            }
        }
    }
}

private func formatMultiplier(_ value: Double) -> String {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "fr_FR")
    f.minimumFractionDigits = 1
    f.maximumFractionDigits = 1
    return (f.string(from: NSNumber(value: value)) ?? "1,0") + "×"
}
#endif
