#if os(macOS)
import SwiftUI
import RoomcraftCore

struct FurnitureInspectorView: View {
    @ObservedObject var model: FurnitureEditorModel

    private var unitLabel: String {
        model.useMillimeters ? "mm" : "cm"
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Inspecteur")
                    .font(.headline)
                Spacer()
                Text(unitLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if let part = model.selectedPart {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        identitySection(part: part)
                        Divider()
                        shapeSection(part: part)
                        Divider()
                        positionSection(part: part)
                        Divider()
                        rotationSection(part: part)
                        Divider()
                        materialSection(part: part)
                    }
                    .padding(12)
                }
            } else {
                VStack {
                    Spacer()
                    Text("Sélectionnez une pièce")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
        }
        .frame(width: 280)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private func identitySection(part: FurniturePart) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Général")
                .font(.subheadline.weight(.semibold))

            VStack(alignment: .leading, spacing: 4) {
                Text("Nom")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Nom de la pièce", text: Binding(
                    get: { part.name },
                    set: { newValue in
                        model.updateSelectedPart { $0.name = newValue }
                    }
                ))
                .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Rôle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Rôle", selection: Binding(
                    get: { part.role },
                    set: { newRole in
                        model.updateSelectedPart { $0.role = newRole }
                    }
                )) {
                    ForEach(FurniturePartRole.allCases) { role in
                        Text(role.label).tag(role.rawValue)
                    }
                }
                .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private func shapeSection(part: FurniturePart) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch part.shape {
            case .box(let width, let height, let depth):
                Text("Forme (boîte)")
                    .font(.subheadline.weight(.semibold))

                NumericMeasureField(
                    label: "Largeur (\(unitLabel))",
                    valueCm: width,
                    useMillimeters: model.useMillimeters,
                    mustBePositive: true,
                    partId: part.id
                ) { newVal in
                    model.updateSelectedPart {
                        if case .box(_, let h, let d) = $0.shape {
                            $0.shape = .box(width: newVal, height: h, depth: d)
                        }
                    }
                }

                NumericMeasureField(
                    label: "Hauteur (\(unitLabel))",
                    valueCm: height,
                    useMillimeters: model.useMillimeters,
                    mustBePositive: true,
                    partId: part.id
                ) { newVal in
                    model.updateSelectedPart {
                        if case .box(let w, _, let d) = $0.shape {
                            $0.shape = .box(width: w, height: newVal, depth: d)
                        }
                    }
                }

                NumericMeasureField(
                    label: "Profondeur (\(unitLabel))",
                    valueCm: depth,
                    useMillimeters: model.useMillimeters,
                    mustBePositive: true,
                    partId: part.id
                ) { newVal in
                    model.updateSelectedPart {
                        if case .box(let w, let h, _) = $0.shape {
                            $0.shape = .box(width: w, height: h, depth: newVal)
                        }
                    }
                }

            case .cylinder(let radius, let height, let segments):
                Text("Forme (cylindre)")
                    .font(.subheadline.weight(.semibold))

                NumericMeasureField(
                    label: "Rayon (\(unitLabel))",
                    valueCm: radius,
                    useMillimeters: model.useMillimeters,
                    mustBePositive: true,
                    partId: part.id
                ) { newVal in
                    model.updateSelectedPart {
                        if case .cylinder(_, let h, let s) = $0.shape {
                            $0.shape = .cylinder(radius: newVal, height: h, segments: s)
                        }
                    }
                }

                NumericMeasureField(
                    label: "Hauteur (\(unitLabel))",
                    valueCm: height,
                    useMillimeters: model.useMillimeters,
                    mustBePositive: true,
                    partId: part.id
                ) { newVal in
                    model.updateSelectedPart {
                        if case .cylinder(let r, _, let s) = $0.shape {
                            $0.shape = .cylinder(radius: r, height: newVal, segments: s)
                        }
                    }
                }

                IntegerMinField(
                    label: "Segments",
                    value: segments,
                    minimum: 3,
                    partId: part.id
                ) { newSegs in
                    model.updateSelectedPart {
                        if case .cylinder(let r, let h, _) = $0.shape {
                            $0.shape = .cylinder(radius: r, height: h, segments: newSegs)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func positionSection(part: FurniturePart) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Position (\(unitLabel))")
                .font(.subheadline.weight(.semibold))

            NumericMeasureField(
                label: "X",
                valueCm: part.position.x,
                useMillimeters: model.useMillimeters,
                mustBePositive: false,
                partId: part.id
            ) { newVal in
                model.updateSelectedPart { $0.position.x = newVal }
            }

            NumericMeasureField(
                label: "Y",
                valueCm: part.position.y,
                useMillimeters: model.useMillimeters,
                mustBePositive: false,
                partId: part.id
            ) { newVal in
                model.updateSelectedPart { $0.position.y = newVal }
            }

            NumericMeasureField(
                label: "Z",
                valueCm: part.position.z,
                useMillimeters: model.useMillimeters,
                mustBePositive: false,
                partId: part.id
            ) { newVal in
                model.updateSelectedPart { $0.position.z = newVal }
            }
        }
    }

    @ViewBuilder
    private func rotationSection(part: FurniturePart) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Rotation")
                .font(.subheadline.weight(.semibold))

            let snapped = snapAngle(part.rotationY)
            Picker("Rotation", selection: Binding(
                get: { snapped },
                set: { newAngle in
                    model.updateSelectedPart { $0.rotationY = Double(newAngle) }
                }
            )) {
                Text("0°").tag(0)
                Text("90°").tag(90)
                Text("180°").tag(180)
                Text("270°").tag(270)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private func materialSection(part: FurniturePart) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Matériau")
                .font(.subheadline.weight(.semibold))

            HStack {
                Text("Couleur")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(part.material.color)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                ColorPicker(
                    "",
                    selection: Binding(
                        get: { FurnitureColor.color(from: part.material.color) },
                        set: { newColor in
                            let hex = FurnitureColor.hexString(from: newColor)
                            model.updateSelectedPart { $0.material.color = hex }
                        }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Rugosité")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.2f", part.material.roughness).replacingOccurrences(of: ".", with: ","))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { part.material.roughness },
                        set: { newVal in
                            model.updateSelectedPart { $0.material.roughness = newVal }
                        }
                    ),
                    in: 0...1
                )
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Métal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(String(format: "%.2f", part.material.metalness).replacingOccurrences(of: ".", with: ","))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: Binding(
                        get: { part.material.metalness },
                        set: { newVal in
                            model.updateSelectedPart { $0.material.metalness = newVal }
                        }
                    ),
                    in: 0...1
                )
            }
        }
    }

    private func snapAngle(_ angle: Double) -> Int {
        let normalized = ((Int(angle.rounded()) % 360) + 360) % 360
        let choices = [0, 90, 180, 270]
        return choices.min(by: { abs($0 - normalized) < abs($1 - normalized) }) ?? 0
    }
}

private struct NumericMeasureField: View {
    let label: String
    let valueCm: Double
    let useMillimeters: Bool
    let mustBePositive: Bool
    let partId: String
    let onCommit: (Double) -> Void

    @State private var text: String = ""
    @State private var isInvalid: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 112, alignment: .leading)

            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.red, lineWidth: isInvalid ? 1.5 : 0)
                )
                .onAppear { syncFromModel() }
                .onChange(of: partId) { _, _ in syncFromModel() }
                .onChange(of: useMillimeters) { _, _ in syncFromModel() }
                .onChange(of: valueCm) { _, _ in
                    if !isFocused {
                        syncFromModel()
                    }
                }
                .onChange(of: text) { _, newValue in
                    validateAndCommit(newValue)
                }
                .onSubmit {
                    validateAndCommit(text)
                    if !isInvalid {
                        syncFromModel()
                    }
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused && !isInvalid {
                        syncFromModel()
                    }
                }
        }
    }

    private func syncFromModel() {
        text = FurnitureNumberFormat.formatCm(valueCm, inMillimeters: useMillimeters)
        isInvalid = mustBePositive ? (valueCm <= 0) : false
    }

    private func validateAndCommit(_ raw: String) {
        guard let parsedCm = FurnitureNumberFormat.parseCm(raw, inMillimeters: useMillimeters) else {
            isInvalid = true
            return
        }
        if mustBePositive && parsedCm <= 0 {
            isInvalid = true
            return
        }
        isInvalid = false
        if abs(parsedCm - valueCm) > 1e-6 {
            onCommit(parsedCm)
        }
    }
}

private struct IntegerMinField: View {
    let label: String
    let value: Int
    let minimum: Int
    let partId: String
    let onCommit: (Int) -> Void

    @State private var text: String = ""
    @State private var isInvalid: Bool = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 112, alignment: .leading)

            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .overlay(
                    RoundedRectangle(cornerRadius: 5)
                        .stroke(Color.red, lineWidth: isInvalid ? 1.5 : 0)
                )
                .onAppear { syncFromModel() }
                .onChange(of: partId) { _, _ in syncFromModel() }
                .onChange(of: value) { _, _ in
                    if !isFocused {
                        syncFromModel()
                    }
                }
                .onChange(of: text) { _, newValue in
                    validateAndCommit(newValue)
                }
                .onSubmit {
                    validateAndCommit(text)
                    if !isInvalid {
                        syncFromModel()
                    }
                }
                .onChange(of: isFocused) { _, focused in
                    if !focused && !isInvalid {
                        syncFromModel()
                    }
                }
        }
    }

    private func syncFromModel() {
        text = "\(value)"
        isInvalid = value < minimum
    }

    private func validateAndCommit(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(trimmed), parsed >= minimum else {
            isInvalid = true
            return
        }
        isInvalid = false
        if parsed != value {
            onCommit(parsed)
        }
    }
}
#endif
