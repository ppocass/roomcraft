#if os(macOS)
import SwiftUI
import RoomcraftCore

// MARK: - Double-click "Modifier" Sheet

struct PlanEditElementSheet: View {
    let element: PlanEditableElement
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    var body: some View {
        switch element {
        case .piece(let piece):
            PieceEditSheet(piece: piece, store: store, onDismiss: onDismiss)
        case .group(let group):
            GroupEditSheet(group: group, store: store, onDismiss: onDismiss)
        case .wall(let wall):
            WallEditSheet(wall: wall, store: store, onDismiss: onDismiss)
        case .room(let room):
            RoomEditSheet(room: room, store: store, onDismiss: onDismiss)
        case .label(let label):
            LabelEditSheet(label: label, store: store, onDismiss: onDismiss)
        case .dimensionLine(let dim):
            DimensionLineEditSheet(dimensionLine: dim, store: store, onDismiss: onDismiss)
        }
    }
}

private struct GroupEditSheet: View {
    let group: PlanGroup
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    @State private var nameText: String
    @State private var xText: String
    @State private var yText: String
    @State private var elevationText: String
    @State private var angleText: String
    @State private var widthText: String
    @State private var depthText: String
    @State private var heightText: String

    init(group: PlanGroup, store: HomeStore, onDismiss: @escaping () -> Void) {
        self.group = group
        self.store = store
        self.onDismiss = onDismiss
        _nameText = State(initialValue: group.name ?? "")
        _xText = State(initialValue: PlanFormatters.numberField(group.x))
        _yText = State(initialValue: PlanFormatters.numberField(group.y))
        _elevationText = State(initialValue: PlanFormatters.numberField(group.elevation))
        _angleText = State(initialValue: PlanFormatters.numberField(group.angle * 180.0 / .pi))
        _widthText = State(initialValue: PlanFormatters.numberField(group.width))
        _depthText = State(initialValue: PlanFormatters.numberField(group.depth))
        _heightText = State(initialValue: PlanFormatters.numberField(group.height))
    }

    private var canSubmit: Bool {
        PlanFormatters.parseNumber(xText) != nil
            && PlanFormatters.parseNumber(yText) != nil
            && PlanFormatters.parseNumber(elevationText) != nil
            && PlanFormatters.parseNumber(angleText) != nil
            && (PlanFormatters.parseNumber(widthText) ?? 0) > 0
            && (PlanFormatters.parseNumber(depthText) ?? 0) > 0
            && (PlanFormatters.parseNumber(heightText) ?? 0) > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modifier le groupe")
                .font(.headline)

            Form {
                TextField("Nom", text: $nameText)
                HStack {
                    TextField("X (cm)", text: $xText)
                    TextField("Y (cm)", text: $yText)
                }
                HStack {
                    TextField("Élévation (cm)", text: $elevationText)
                    TextField("Angle (°)", text: $angleText)
                }
                HStack {
                    TextField("Largeur (cm)", text: $widthText)
                    TextField("Profondeur (cm)", text: $depthText)
                    TextField("Hauteur (cm)", text: $heightText)
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { applyAndDismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func applyAndDismiss() {
        guard let x = PlanFormatters.parseNumber(xText),
              let y = PlanFormatters.parseNumber(yText),
              let elevation = PlanFormatters.parseNumber(elevationText),
              let angleDeg = PlanFormatters.parseNumber(angleText),
              let width = PlanFormatters.parseNumber(widthText), width > 0,
              let depth = PlanFormatters.parseNumber(depthText), depth > 0,
              let height = PlanFormatters.parseNumber(heightText), height > 0 else {
            return
        }
        let trimmedName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextName: String? = trimmedName.isEmpty ? nil : trimmedName
        let angleRad = angleDeg * .pi / 180.0
        let groupId = group.id
        let labelTitle = nextName ?? "groupe"

        store.apply("Modifier \(labelTitle)") { doc in
            try doc.movePiece(id: groupId, x: x, y: y, angle: angleRad)
            try doc.resizePiece(id: groupId, width: width, depth: depth, height: height)
            try doc.setPieceElevation(id: groupId, elevation: elevation)
            try doc.updateElement(id: groupId) { el in
                el.setAttribute("name", nextName)
            }
        }
        onDismiss()
    }
}

private struct PieceEditSheet: View {
    let piece: HomePiece
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    @State private var nameText: String
    @State private var xText: String
    @State private var yText: String
    @State private var elevationText: String
    @State private var angleText: String
    @State private var widthText: String
    @State private var depthText: String
    @State private var heightText: String
    @State private var visible: Bool
    @State private var modelMirrored: Bool

    init(piece: HomePiece, store: HomeStore, onDismiss: @escaping () -> Void) {
        self.piece = piece
        self.store = store
        self.onDismiss = onDismiss
        _nameText = State(initialValue: piece.name ?? "")
        _xText = State(initialValue: PlanFormatters.numberField(piece.x))
        _yText = State(initialValue: PlanFormatters.numberField(piece.y))
        _elevationText = State(initialValue: PlanFormatters.numberField(piece.elevation))
        _angleText = State(initialValue: PlanFormatters.numberField(piece.angle * 180.0 / .pi))
        _widthText = State(initialValue: PlanFormatters.numberField(piece.width))
        _depthText = State(initialValue: PlanFormatters.numberField(piece.depth))
        _heightText = State(initialValue: PlanFormatters.numberField(piece.height))
        _visible = State(initialValue: piece.visible)
        _modelMirrored = State(initialValue: piece.modelMirrored)
    }

    private var canSubmit: Bool {
        PlanFormatters.parseNumber(xText) != nil
            && PlanFormatters.parseNumber(yText) != nil
            && PlanFormatters.parseNumber(elevationText) != nil
            && PlanFormatters.parseNumber(angleText) != nil
            && (PlanFormatters.parseNumber(widthText) ?? 0) > 0
            && (PlanFormatters.parseNumber(depthText) ?? 0) > 0
            && (PlanFormatters.parseNumber(heightText) ?? 0) > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(piece.kind == .doorOrWindow ? "Modifier l'ouverture" : "Modifier le meuble")
                .font(.headline)

            Form {
                TextField("Nom", text: $nameText)
                HStack {
                    TextField("X (cm)", text: $xText)
                    TextField("Y (cm)", text: $yText)
                }
                HStack {
                    TextField("Élévation (cm)", text: $elevationText)
                    TextField("Angle (°)", text: $angleText)
                }
                HStack {
                    TextField("Largeur (cm)", text: $widthText)
                    TextField("Profondeur (cm)", text: $depthText)
                    TextField("Hauteur (cm)", text: $heightText)
                }
                Toggle("Visible", isOn: $visible)
                Toggle("Miroir", isOn: $modelMirrored)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { applyAndDismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 440)
    }

    private func applyAndDismiss() {
        guard let x = PlanFormatters.parseNumber(xText),
              let y = PlanFormatters.parseNumber(yText),
              let elevation = PlanFormatters.parseNumber(elevationText),
              let angleDeg = PlanFormatters.parseNumber(angleText),
              let width = PlanFormatters.parseNumber(widthText), width > 0,
              let depth = PlanFormatters.parseNumber(depthText), depth > 0,
              let height = PlanFormatters.parseNumber(heightText), height > 0 else {
            return
        }
        let trimmedName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextName: String? = trimmedName.isEmpty ? nil : trimmedName
        let angleRad = angleDeg * .pi / 180.0
        let pieceId = piece.id
        let isVisible = visible
        let isMirrored = modelMirrored
        let labelTitle = nextName ?? "meuble"

        store.apply("Modifier \(labelTitle)") { doc in
            try doc.movePiece(id: pieceId, x: x, y: y, angle: angleRad)
            try doc.resizePiece(id: pieceId, width: width, depth: depth, height: height)
            try doc.setPieceElevation(id: pieceId, elevation: elevation)
            try doc.updateElement(id: pieceId) { el in
                el.setAttribute("name", nextName)
                el.setAttribute("visible", isVisible ? "true" : "false")
                el.setAttribute("modelMirrored", isMirrored ? "true" : "false")
            }
        }
        onDismiss()
    }
}

private struct WallEditSheet: View {
    let wall: HomeWall
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    @State private var startXText: String
    @State private var startYText: String
    @State private var endXText: String
    @State private var endYText: String
    @State private var thicknessText: String
    @State private var heightText: String
    @State private var heightAtEndText: String

    @State private var leftEnabled: Bool
    @State private var leftHeightText: String
    @State private var leftThicknessText: String
    @State private var leftColor: Color

    @State private var rightEnabled: Bool
    @State private var rightHeightText: String
    @State private var rightThicknessText: String
    @State private var rightColor: Color

    init(wall: HomeWall, store: HomeStore, onDismiss: @escaping () -> Void) {
        self.wall = wall
        self.store = store
        self.onDismiss = onDismiss

        _startXText = State(initialValue: PlanFormatters.numberField(wall.start.x))
        _startYText = State(initialValue: PlanFormatters.numberField(wall.start.y))
        _endXText = State(initialValue: PlanFormatters.numberField(wall.end.x))
        _endYText = State(initialValue: PlanFormatters.numberField(wall.end.y))
        _thicknessText = State(initialValue: PlanFormatters.numberField(wall.thickness))
        _heightText = State(initialValue: wall.height.map(PlanFormatters.numberField) ?? "")
        _heightAtEndText = State(initialValue: wall.heightAtEnd.map(PlanFormatters.numberField) ?? "")

        let defH = AppPreferences.shared.baseboardHeight
        let defT = AppPreferences.shared.baseboardThickness
        let defColor = PlanFormatters.color(fromARGB: PlanFormatters.argb(fromHex: AppPreferences.shared.baseboardColor))

        _leftEnabled = State(initialValue: wall.leftBaseboard != nil)
        _leftHeightText = State(initialValue: PlanFormatters.numberField(wall.leftBaseboard?.height ?? defH))
        _leftThicknessText = State(initialValue: PlanFormatters.numberField(wall.leftBaseboard?.thickness ?? defT))
        _leftColor = State(initialValue: wall.leftBaseboard.map { PlanFormatters.color(fromARGB: $0.color) } ?? defColor)

        _rightEnabled = State(initialValue: wall.rightBaseboard != nil)
        _rightHeightText = State(initialValue: PlanFormatters.numberField(wall.rightBaseboard?.height ?? defH))
        _rightThicknessText = State(initialValue: PlanFormatters.numberField(wall.rightBaseboard?.thickness ?? defT))
        _rightColor = State(initialValue: wall.rightBaseboard.map { PlanFormatters.color(fromARGB: $0.color) } ?? defColor)
    }

    private var canSubmit: Bool {
        guard PlanFormatters.parseNumber(startXText) != nil,
              PlanFormatters.parseNumber(startYText) != nil,
              PlanFormatters.parseNumber(endXText) != nil,
              PlanFormatters.parseNumber(endYText) != nil,
              let t = PlanFormatters.parseNumber(thicknessText), t > 0 else {
            return false
        }
        if !heightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           (PlanFormatters.parseNumber(heightText) ?? 0) <= 0 {
            return false
        }
        if !heightAtEndText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           (PlanFormatters.parseNumber(heightAtEndText) ?? 0) <= 0 {
            return false
        }
        if leftEnabled {
            guard (PlanFormatters.parseNumber(leftHeightText) ?? 0) > 0,
                  (PlanFormatters.parseNumber(leftThicknessText) ?? 0) > 0 else { return false }
        }
        if rightEnabled {
            guard (PlanFormatters.parseNumber(rightHeightText) ?? 0) > 0,
                  (PlanFormatters.parseNumber(rightThicknessText) ?? 0) > 0 else { return false }
        }
        return true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modifier le mur")
                .font(.headline)

            Form {
                Section("Extrémités") {
                    HStack {
                        TextField("Début X (cm)", text: $startXText)
                        TextField("Début Y (cm)", text: $startYText)
                    }
                    HStack {
                        TextField("Fin X (cm)", text: $endXText)
                        TextField("Fin Y (cm)", text: $endYText)
                    }
                }

                Section("Dimensions") {
                    TextField("Épaisseur (cm)", text: $thicknessText)
                    TextField("Hauteur (cm, vide = défaut)", text: $heightText)
                    TextField("Hauteur en fin (cm, vide = identique)", text: $heightAtEndText)
                }

                Section("Plinthe gauche") {
                    Toggle("Activer la plinthe gauche", isOn: $leftEnabled)
                    if leftEnabled {
                        HStack {
                            TextField("Hauteur (cm)", text: $leftHeightText)
                            TextField("Épaisseur (cm)", text: $leftThicknessText)
                            ColorPicker("Couleur", selection: $leftColor, supportsOpacity: false)
                        }
                    }
                }

                Section("Plinthe droite") {
                    Toggle("Activer la plinthe droite", isOn: $rightEnabled)
                    if rightEnabled {
                        HStack {
                            TextField("Hauteur (cm)", text: $rightHeightText)
                            TextField("Épaisseur (cm)", text: $rightThicknessText)
                            ColorPicker("Couleur", selection: $rightColor, supportsOpacity: false)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { applyAndDismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 480)
    }

    private func applyAndDismiss() {
        guard let sx = PlanFormatters.parseNumber(startXText),
              let sy = PlanFormatters.parseNumber(startYText),
              let ex = PlanFormatters.parseNumber(endXText),
              let ey = PlanFormatters.parseNumber(endYText),
              let thickness = PlanFormatters.parseNumber(thicknessText), thickness > 0 else {
            return
        }

        let trimmedH = heightText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextHeight: Double? = trimmedH.isEmpty ? nil : PlanFormatters.parseNumber(trimmedH)

        let trimmedEndH = heightAtEndText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextHeightAtEnd: Double? = trimmedEndH.isEmpty ? nil : PlanFormatters.parseNumber(trimmedEndH)

        let nextLeftBB: HomeBaseboard?
        if leftEnabled,
           let lh = PlanFormatters.parseNumber(leftHeightText), lh > 0,
           let lt = PlanFormatters.parseNumber(leftThicknessText), lt > 0 {
            nextLeftBB = HomeBaseboard(
                thickness: lt,
                height: lh,
                color: PlanFormatters.argb(from: leftColor),
                texture: wall.leftBaseboard?.texture ?? false
            )
        } else {
            nextLeftBB = nil
        }

        let nextRightBB: HomeBaseboard?
        if rightEnabled,
           let rh = PlanFormatters.parseNumber(rightHeightText), rh > 0,
           let rt = PlanFormatters.parseNumber(rightThicknessText), rt > 0 {
            nextRightBB = HomeBaseboard(
                thickness: rt,
                height: rh,
                color: PlanFormatters.argb(from: rightColor),
                texture: wall.rightBaseboard?.texture ?? false
            )
        } else {
            nextRightBB = nil
        }

        let wallId = wall.id
        let startPt = PlanPoint(x: sx, y: sy)
        let endPt = PlanPoint(x: ex, y: ey)

        store.apply("Modifier le mur") { doc in
            try doc.moveWall(id: wallId, start: startPt, end: endPt)
            try doc.updateElement(id: wallId) { el in
                el.setAttribute("thickness", sh3dNumber(thickness))
                el.setAttribute("height", nextHeight.map(sh3dNumber))
                el.setAttribute("heightAtEnd", nextHeightAtEnd.map(sh3dNumber))
            }
            try doc.setBaseboard(wallId: wallId, side: .left, nextLeftBB)
            try doc.setBaseboard(wallId: wallId, side: .right, nextRightBB)
        }
        onDismiss()
    }
}

private struct RoomEditSheet: View {
    let room: HomeRoom
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    @State private var nameText: String
    @State private var floorVisible: Bool
    @State private var ceilingVisible: Bool

    init(room: HomeRoom, store: HomeStore, onDismiss: @escaping () -> Void) {
        self.room = room
        self.store = store
        self.onDismiss = onDismiss
        _nameText = State(initialValue: room.name ?? "")
        _floorVisible = State(initialValue: room.floorVisible)
        _ceilingVisible = State(initialValue: room.ceilingVisible)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modifier la pièce")
                .font(.headline)

            Form {
                TextField("Nom", text: $nameText)
                Toggle("Sol visible", isOn: $floorVisible)
                Toggle("Plafond visible", isOn: $ceilingVisible)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { applyAndDismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 380)
    }

    private func applyAndDismiss() {
        let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextName: String? = trimmed.isEmpty ? nil : trimmed
        let roomId = room.id
        let isFloorVisible = floorVisible
        let isCeilingVisible = ceilingVisible

        store.apply("Modifier la pièce") { doc in
            try doc.renameRoom(id: roomId, name: nextName)
            try doc.updateElement(id: roomId) { el in
                el.setAttribute("floorVisible", isFloorVisible ? "true" : "false")
                el.setAttribute("ceilingVisible", isCeilingVisible ? "true" : "false")
            }
        }
        onDismiss()
    }
}

private struct LabelEditSheet: View {
    let label: HomeLabel
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    @State private var textValue: String

    init(label: HomeLabel, store: HomeStore, onDismiss: @escaping () -> Void) {
        self.label = label
        self.store = store
        self.onDismiss = onDismiss
        _textValue = State(initialValue: label.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modifier le texte")
                .font(.headline)

            Form {
                TextField("Texte", text: $textValue)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { applyAndDismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(textValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 360)
    }

    private func applyAndDismiss() {
        let trimmed = textValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let labelId = label.id
        store.apply("Modifier le texte") { doc in
            try doc.updateElement(id: labelId) { el in
                if let idx = el.children.firstIndex(where: {
                    if case .element(let child) = $0 { return child.name == "text" }
                    return false
                }), case .element(var textEl) = el.children[idx] {
                    textEl.children = [.text(trimmed)]
                    el.children[idx] = .element(textEl)
                } else {
                    el.children.append(.element(XElement(name: "text", children: [.text(trimmed)])))
                }
            }
        }
        onDismiss()
    }
}

/// Édition d'une cote : longueur du trait de mesure (les extrémités restent sur leur direction) et décalage.
private struct DimensionLineEditSheet: View {
    let dimensionLine: HomeDimensionLine
    @ObservedObject var store: HomeStore
    let onDismiss: () -> Void

    @State private var lengthText: String
    @State private var offsetText: String
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case length, offset
    }

    init(dimensionLine: HomeDimensionLine, store: HomeStore, onDismiss: @escaping () -> Void) {
        self.dimensionLine = dimensionLine
        self.store = store
        self.onDismiss = onDismiss
        let length = hypot(
            dimensionLine.end.x - dimensionLine.start.x,
            dimensionLine.end.y - dimensionLine.start.y
        )
        _lengthText = State(initialValue: PlanFormatters.numberField(length))
        _offsetText = State(initialValue: PlanFormatters.numberField(dimensionLine.offset))
    }

    private var canSubmit: Bool {
        (PlanFormatters.parseNumber(lengthText) ?? 0) > 0 && PlanFormatters.parseNumber(offsetText) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Modifier la cote")
                .font(.headline)

            Form {
                TextField("Longueur (cm)", text: $lengthText)
                    .focused($focus, equals: .length)
                    .onSubmit { applyAndDismiss() }
                TextField("Décalage (cm)", text: $offsetText)
                    .focused($focus, equals: .offset)
                    .onSubmit { applyAndDismiss() }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onDismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { applyAndDismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 360)
        .onChange(of: focus) { oldValue, newValue in
            if oldValue != nil, newValue == nil {
                applyAndDismiss()
            }
        }
    }

    private func applyAndDismiss() {
        guard let length = PlanFormatters.parseNumber(lengthText), length > 0,
              let offset = PlanFormatters.parseNumber(offsetText) else {
            return
        }
        let dimId = dimensionLine.id
        let start = dimensionLine.start
        let end = dimensionLine.end
        let dx = end.x - start.x
        let dy = end.y - start.y
        let currentLength = hypot(dx, dy)
        let ux = currentLength > 1e-6 ? dx / currentLength : 1.0
        let uy = currentLength > 1e-6 ? dy / currentLength : 0.0
        let nextEnd = PlanPoint(x: start.x + ux * length, y: start.y + uy * length)

        store.apply("Modifier la cote") { doc in
            try doc.updateElement(id: dimId) { el in
                el.setAttribute("xEnd", sh3dNumber(nextEnd.x))
                el.setAttribute("yEnd", sh3dNumber(nextEnd.y))
                el.setAttribute("offset", sh3dNumber(offset))
            }
        }
        onDismiss()
    }
}

// MARK: - Wall Segment Numerical Input Sheet (Entrée during Wall Tool)

struct WallSegmentInputSheet: View {
    let initialLengthCm: Double
    let initialAngleDeg: Double
    let onConfirm: (Double, Double) -> Void
    let onCancel: () -> Void

    @State private var lengthText: String
    @State private var angleText: String

    init(
        initialLengthCm: Double,
        initialAngleDeg: Double,
        onConfirm: @escaping (Double, Double) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.initialLengthCm = initialLengthCm
        self.initialAngleDeg = initialAngleDeg
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        _lengthText = State(initialValue: PlanFormatters.numberField(max(1.0, initialLengthCm)))
        _angleText = State(initialValue: PlanFormatters.numberField(initialAngleDeg))
    }

    private var canConfirm: Bool {
        (PlanFormatters.parseNumber(lengthText) ?? 0) > 0.5
            && PlanFormatters.parseNumber(angleText) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Dimensions du mur")
                .font(.headline)

            Form {
                TextField("Longueur (cm)", text: $lengthText)
                TextField("Angle (°)", text: $angleText)
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("Annuler") { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Valider") { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConfirm)
            }
        }
        .padding(18)
        .frame(width: 320)
    }

    private func submit() {
        guard let len = PlanFormatters.parseNumber(lengthText), len > 0.5,
              let deg = PlanFormatters.parseNumber(angleText) else { return }
        onConfirm(len, deg)
    }
}

// MARK: - Inline Floating Text Input (Text Tool)

struct InlineLabelEditorOverlay: View {
    let placement: PendingLabelPlacement
    let canvasSize: CGSize
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var clampedPosition: CGPoint {
        let halfW: CGFloat = 110
        let halfH: CGFloat = 24
        let x = min(max(halfW + 8, placement.screenPoint.x), max(halfW + 8, canvasSize.width - halfW - 8))
        let y = min(max(halfH + 8, placement.screenPoint.y), max(halfH + 8, canvasSize.height - halfH - 8))
        return CGPoint(x: x, y: y)
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField("Texte...", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 170)
                .focused($isFocused)
                .onSubmit {
                    onCommit(text)
                }
                .onExitCommand {
                    onCancel()
                }
            Button("OK") {
                onCommit(text)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(6)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(radius: 4)
        .position(clampedPosition)
        .onAppear {
            isFocused = true
            // The field gets the focus after the Task launched by the click: tell the coordinator so the menus
            // (Coller, Annuler...) switch to the text first responder right away.
            Task { @MainActor in
                AppCoordinator.shared.refreshWindowAndResponderState()
            }
        }
        .onDisappear {
            Task { @MainActor in
                AppCoordinator.shared.refreshWindowAndResponderState()
            }
        }
    }
}
#endif
