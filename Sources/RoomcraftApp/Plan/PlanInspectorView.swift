#if os(macOS)
import SwiftUI
import RoomcraftCore

struct PlanInspectorView: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var prefs = AppPreferences.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                content
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 280)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var content: some View {
        if store.selection.isEmpty {
            Text("Aucun élément sélectionné")
                .foregroundStyle(.secondary)
                .font(.callout)
        } else if store.selection.count > 1 {
            Text("\(store.selection.count) éléments sélectionnés")
                .font(.headline)
        } else if let id = store.selection.first {
            if let piece = store.snapshot.pieces.first(where: { $0.id == id }) {
                PieceInspectorSection(store: store, piece: piece)
                    .id(piece.id)
            } else if let groupEl = store.document.home.element(id: id), groupEl.name == "furnitureGroup" {
                GroupInspectorSection(store: store, groupId: id, groupEl: groupEl)
                    .id(id)
            } else if let wall = store.snapshot.walls.first(where: { $0.id == id }) {
                WallInspectorSection(store: store, wall: wall, defaultWallHeight: store.snapshot.wallHeight)
                    .id(wall.id)
            } else if let room = store.snapshot.rooms.first(where: { $0.id == id }) {
                RoomInspectorSection(store: store, room: room)
                    .id(room.id)
            } else if let label = store.snapshot.labels.first(where: { $0.id == id }) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Étiquette").font(.headline)
                    Text(label.text).font(.callout)
                }
            } else if let dim = store.snapshot.dimensionLines.first(where: { $0.id == id }) {
                let len = hypot(dim.end.x - dim.start.x, dim.end.y - dim.start.y)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Cote").font(.headline)
                    InspectorReadOnlyRow(label: "Longueur", value: PlanFormatters.cm(len, decimalsIfNeeded: true))
                }
            } else {
                Text("Élément introuvable")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
    }
}

private struct PieceInspectorSection: View {
    @ObservedObject var store: HomeStore
    let piece: HomePiece

    @Environment(\.openWindow) private var openWindow

    @State private var nameText = ""
    @State private var xText = ""
    @State private var yText = ""
    @State private var angleText = ""
    @State private var widthText = ""
    @State private var depthText = ""
    @State private var heightText = ""
    @State private var elevationText = ""

    private var pieceLabel: String {
        let trimmed = piece.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "meuble" : trimmed
    }

    private var hasRecipe: Bool {
        (try? FurnitureBaking.recipe(pieceId: piece.id, in: store.document)) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(piece.kind == .doorOrWindow ? "Ouverture" : "Meuble")
                .font(.headline)

            InspectorTextFieldRow(label: "Nom", text: $nameText) {
                let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                let nextName: String? = trimmed.isEmpty ? nil : trimmed
                store.apply("Renommer \(pieceLabel)") { doc in
                    try doc.updateElement(id: piece.id) { el in
                        el.setAttribute("name", nextName)
                    }
                }
            }

            Divider()

            InspectorTextFieldRow(label: "X (cm)", text: $xText) {
                guard let val = PlanFormatters.parseNumber(xText) else {
                    xText = PlanFormatters.numberField(piece.x)
                    return
                }
                store.apply("Déplacer \(pieceLabel)") { doc in
                    try doc.movePiece(id: piece.id, x: val, y: piece.y)
                }
            }

            InspectorTextFieldRow(label: "Y (cm)", text: $yText) {
                guard let val = PlanFormatters.parseNumber(yText) else {
                    yText = PlanFormatters.numberField(piece.y)
                    return
                }
                store.apply("Déplacer \(pieceLabel)") { doc in
                    try doc.movePiece(id: piece.id, x: piece.x, y: val)
                }
            }

            InspectorTextFieldRow(label: "Angle (°)", text: $angleText) {
                guard let deg = PlanFormatters.parseNumber(angleText) else {
                    angleText = PlanFormatters.numberField(piece.angle * 180.0 / .pi)
                    return
                }
                let rad = deg * .pi / 180.0
                store.apply("Pivoter \(pieceLabel)") { doc in
                    try doc.movePiece(id: piece.id, x: piece.x, y: piece.y, angle: rad)
                }
            }

            Divider()

            InspectorTextFieldRow(label: "Largeur (cm)", text: $widthText) {
                guard let val = PlanFormatters.parseNumber(widthText), val > 0 else {
                    widthText = PlanFormatters.numberField(piece.width)
                    return
                }
                store.apply("Redimensionner \(pieceLabel)") { doc in
                    try doc.resizePiece(id: piece.id, width: val, depth: piece.depth, height: piece.height)
                }
            }

            InspectorTextFieldRow(label: "Profondeur (cm)", text: $depthText) {
                guard let val = PlanFormatters.parseNumber(depthText), val > 0 else {
                    depthText = PlanFormatters.numberField(piece.depth)
                    return
                }
                store.apply("Redimensionner \(pieceLabel)") { doc in
                    try doc.resizePiece(id: piece.id, width: piece.width, depth: val, height: piece.height)
                }
            }

            InspectorTextFieldRow(label: "Hauteur (cm)", text: $heightText) {
                guard let val = PlanFormatters.parseNumber(heightText), val > 0 else {
                    heightText = PlanFormatters.numberField(piece.height)
                    return
                }
                store.apply("Redimensionner \(pieceLabel)") { doc in
                    try doc.resizePiece(id: piece.id, width: piece.width, depth: piece.depth, height: val)
                }
            }

            InspectorTextFieldRow(label: "Élévation (cm)", text: $elevationText) {
                guard let val = PlanFormatters.parseNumber(elevationText) else {
                    elevationText = PlanFormatters.numberField(piece.elevation)
                    return
                }
                store.apply("Modifier élévation \(pieceLabel)") { doc in
                    try doc.setPieceElevation(id: piece.id, elevation: val)
                }
            }

            if hasRecipe {
                Divider()
                Button("Modifier ce meuble") {
                    openWindow(
                        id: RoomcraftWindowKind.furniture.rawValue,
                        value: WindowTarget(storeId: store.id, pieceId: piece.id)
                    )
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear(perform: syncFields)
        .onChange(of: piece) { _, _ in syncFields() }
    }

    private func syncFields() {
        nameText = piece.name ?? ""
        xText = PlanFormatters.numberField(piece.x)
        yText = PlanFormatters.numberField(piece.y)
        angleText = PlanFormatters.numberField(piece.angle * 180.0 / .pi)
        widthText = PlanFormatters.numberField(piece.width)
        depthText = PlanFormatters.numberField(piece.depth)
        heightText = PlanFormatters.numberField(piece.height)
        elevationText = PlanFormatters.numberField(piece.elevation)
    }
}

private struct GroupInspectorSection: View {
    @ObservedObject var store: HomeStore
    let groupId: String
    let groupEl: XElement

    @State private var nameText = ""
    @State private var xText = ""
    @State private var yText = ""
    @State private var angleText = ""
    @State private var widthText = ""
    @State private var depthText = ""
    @State private var heightText = ""
    @State private var elevationText = ""

    private var groupX: Double { sh3dParseNumber(groupEl.attribute("x")) ?? 0 }
    private var groupY: Double { sh3dParseNumber(groupEl.attribute("y")) ?? 0 }
    private var groupAngle: Double { sh3dParseNumber(groupEl.attribute("angle")) ?? 0 }
    private var groupWidth: Double { sh3dParseNumber(groupEl.attribute("width")) ?? 10 }
    private var groupDepth: Double { sh3dParseNumber(groupEl.attribute("depth")) ?? 10 }
    private var groupHeight: Double { sh3dParseNumber(groupEl.attribute("height")) ?? 10 }
    private var groupElevation: Double { sh3dParseNumber(groupEl.attribute("elevation")) ?? 0 }
    private var groupName: String { groupEl.attribute("name") ?? "" }

    private var groupLabel: String {
        let trimmed = groupName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "groupe" : trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Groupe").font(.headline)

            InspectorTextFieldRow(label: "Nom", text: $nameText) {
                let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                let nextName: String? = trimmed.isEmpty ? nil : trimmed
                store.apply("Renommer \(groupLabel)") { doc in
                    try doc.updateElement(id: groupId) { el in
                        el.setAttribute("name", nextName)
                    }
                }
            }

            Divider()

            InspectorTextFieldRow(label: "X (cm)", text: $xText) {
                guard let val = PlanFormatters.parseNumber(xText) else {
                    xText = PlanFormatters.numberField(groupX)
                    return
                }
                let y = groupY
                store.apply("Déplacer \(groupLabel)") { doc in
                    try doc.movePiece(id: groupId, x: val, y: y)
                }
            }

            InspectorTextFieldRow(label: "Y (cm)", text: $yText) {
                guard let val = PlanFormatters.parseNumber(yText) else {
                    yText = PlanFormatters.numberField(groupY)
                    return
                }
                let x = groupX
                store.apply("Déplacer \(groupLabel)") { doc in
                    try doc.movePiece(id: groupId, x: x, y: val)
                }
            }

            InspectorTextFieldRow(label: "Angle (°)", text: $angleText) {
                guard let deg = PlanFormatters.parseNumber(angleText) else {
                    angleText = PlanFormatters.numberField(groupAngle * 180.0 / .pi)
                    return
                }
                let x = groupX
                let y = groupY
                let rad = deg * .pi / 180.0
                store.apply("Pivoter \(groupLabel)") { doc in
                    try doc.movePiece(id: groupId, x: x, y: y, angle: rad)
                }
            }

            Divider()

            InspectorTextFieldRow(label: "Largeur (cm)", text: $widthText) {
                guard let val = PlanFormatters.parseNumber(widthText), val > 0 else {
                    widthText = PlanFormatters.numberField(groupWidth)
                    return
                }
                let d = groupDepth
                let h = groupHeight
                store.apply("Redimensionner \(groupLabel)") { doc in
                    try doc.resizePiece(id: groupId, width: val, depth: d, height: h)
                }
            }

            InspectorTextFieldRow(label: "Profondeur (cm)", text: $depthText) {
                guard let val = PlanFormatters.parseNumber(depthText), val > 0 else {
                    depthText = PlanFormatters.numberField(groupDepth)
                    return
                }
                let w = groupWidth
                let h = groupHeight
                store.apply("Redimensionner \(groupLabel)") { doc in
                    try doc.resizePiece(id: groupId, width: w, depth: val, height: h)
                }
            }

            InspectorTextFieldRow(label: "Hauteur (cm)", text: $heightText) {
                guard let val = PlanFormatters.parseNumber(heightText), val > 0 else {
                    heightText = PlanFormatters.numberField(groupHeight)
                    return
                }
                let w = groupWidth
                let d = groupDepth
                store.apply("Redimensionner \(groupLabel)") { doc in
                    try doc.resizePiece(id: groupId, width: w, depth: d, height: val)
                }
            }

            InspectorTextFieldRow(label: "Élévation (cm)", text: $elevationText) {
                guard let val = PlanFormatters.parseNumber(elevationText) else {
                    elevationText = PlanFormatters.numberField(groupElevation)
                    return
                }
                store.apply("Modifier élévation \(groupLabel)") { doc in
                    try doc.setPieceElevation(id: groupId, elevation: val)
                }
            }

            Divider()

            Button("Dissocier") {
                Task {
                    do {
                        let childIdsBox = PlanResultBox<[String]>([])
                        let changed = try await store.session.apply("Dissocier") { doc in
                            let childIds = try doc.ungroupPieces(groupId)
                            childIdsBox.set(childIds)
                        }
                        if changed {
                            await store.refresh()
                            store.selection = Set(childIdsBox.get())
                        }
                    } catch {
                        store.lastError = "Dissocier : \(error)"
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear(perform: syncFields)
        .onChange(of: groupEl) { _, _ in syncFields() }
    }

    private func syncFields() {
        nameText = groupName
        xText = PlanFormatters.numberField(groupX)
        yText = PlanFormatters.numberField(groupY)
        angleText = PlanFormatters.numberField(groupAngle * 180.0 / .pi)
        widthText = PlanFormatters.numberField(groupWidth)
        depthText = PlanFormatters.numberField(groupDepth)
        heightText = PlanFormatters.numberField(groupHeight)
        elevationText = PlanFormatters.numberField(groupElevation)
    }
}

private struct WallInspectorSection: View {
    @ObservedObject var store: HomeStore
    let wall: HomeWall
    let defaultWallHeight: Double?

    private var lengthCm: Double {
        hypot(wall.end.x - wall.start.x, wall.end.y - wall.start.y)
    }

    private var heightText: String {
        if let h = wall.height ?? defaultWallHeight {
            return PlanFormatters.cm(h, decimalsIfNeeded: true)
        }
        return "—"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mur").font(.headline)

            InspectorReadOnlyRow(label: "Longueur", value: PlanFormatters.cm(lengthCm, decimalsIfNeeded: true))
            InspectorReadOnlyRow(label: "Épaisseur", value: PlanFormatters.cm(wall.thickness, decimalsIfNeeded: true))
            InspectorReadOnlyRow(label: "Hauteur", value: heightText)

            Divider()

            BaseboardEditorSection(
                title: "Plinthe gauche",
                wallId: wall.id,
                side: .left,
                baseboard: wall.leftBaseboard,
                store: store
            )

            Divider()

            BaseboardEditorSection(
                title: "Plinthe droite",
                wallId: wall.id,
                side: .right,
                baseboard: wall.rightBaseboard,
                store: store
            )
        }
    }
}

private struct BaseboardEditorSection: View {
    let title: String
    let wallId: String
    let side: BaseboardSide
    let baseboard: HomeBaseboard?
    @ObservedObject var store: HomeStore

    @State private var heightText = ""
    @State private var thicknessText = ""
    /// Couleur choisie dans le sélecteur, appliquée une fois le choix terminé (0,4 s sans changement).
    @State private var pickerColor: Color = .white
    @State private var colorCommitTask: Task<Void, Never>?

    private var sideLabel: String { side == .left ? "gauche" : "droite" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: Binding(
                get: { baseboard != nil },
                set: { enabled in
                    if enabled {
                        let prefs = AppPreferences.shared
                        let created = baseboard ?? HomeBaseboard(
                            thickness: prefs.baseboardThickness,
                            height: prefs.baseboardHeight,
                            color: PlanFormatters.argb(fromHex: prefs.baseboardColor) ?? 0xFFFFFFFF
                        )
                        store.apply("Activer plinthe \(sideLabel)") { doc in
                            try doc.setBaseboard(wallId: wallId, side: side, created)
                        }
                    } else {
                        store.apply("Supprimer plinthe \(sideLabel)") { doc in
                            try doc.setBaseboard(wallId: wallId, side: side, nil)
                        }
                    }
                }
            ))
            .font(.subheadline.weight(.medium))

            if let bb = baseboard {
                InspectorTextFieldRow(label: "Hauteur (cm)", text: $heightText) {
                    guard let val = PlanFormatters.parseNumber(heightText), val > 0 else {
                        heightText = PlanFormatters.numberField(bb.height)
                        return
                    }
                    let updated = HomeBaseboard(thickness: bb.thickness, height: val, color: bb.color, texture: bb.texture)
                    store.apply("Modifier plinthe \(sideLabel)") { doc in
                        try doc.setBaseboard(wallId: wallId, side: side, updated)
                    }
                }

                InspectorTextFieldRow(label: "Épaisseur (cm)", text: $thicknessText) {
                    guard let val = PlanFormatters.parseNumber(thicknessText), val > 0 else {
                        thicknessText = PlanFormatters.numberField(bb.thickness)
                        return
                    }
                    let updated = HomeBaseboard(thickness: val, height: bb.height, color: bb.color, texture: bb.texture)
                    store.apply("Modifier plinthe \(sideLabel)") { doc in
                        try doc.setBaseboard(wallId: wallId, side: side, updated)
                    }
                }

                HStack {
                    Text("Couleur")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ColorPicker(
                        "",
                        selection: Binding(
                            get: { pickerColor },
                            set: { newColor in
                                pickerColor = newColor
                                scheduleColorCommit()
                            }
                        ),
                        supportsOpacity: false
                    )
                    .labelsHidden()
                }
            }
        }
        .onAppear(perform: syncFields)
        .onChange(of: baseboard) { _, _ in syncFields() }
        .onDisappear {
            colorCommitTask?.cancel()
            colorCommitTask = nil
            commitColorIfNeeded()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            // Fin du choix de couleur (la roue se ferme) : un seul pas d'annulation.
            colorCommitTask?.cancel()
            colorCommitTask = nil
            commitColorIfNeeded()
        }
    }

    /// Groups the continuous updates of the ColorPicker: the colour is written once the user stops changing it for
    /// 0.4 s (or when the colour well closes), so one colour choice is one undo step.
    private func scheduleColorCommit() {
        colorCommitTask?.cancel()
        colorCommitTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            commitColorIfNeeded()
        }
    }

    private func commitColorIfNeeded() {
        guard let bb = baseboard else { return }
        let argb = PlanFormatters.argb(from: pickerColor)
        guard argb != bb.color else { return }
        let updated = HomeBaseboard(thickness: bb.thickness, height: bb.height, color: argb, texture: bb.texture)
        store.apply("Couleur plinthe \(sideLabel)") { doc in
            try doc.setBaseboard(wallId: wallId, side: side, updated)
        }
    }

    private func syncFields() {
        if let bb = baseboard {
            heightText = PlanFormatters.numberField(bb.height)
            thicknessText = PlanFormatters.numberField(bb.thickness)
            if colorCommitTask == nil {
                pickerColor = PlanFormatters.color(fromARGB: bb.color)
            }
        } else {
            heightText = ""
            thicknessText = ""
        }
    }
}

private struct RoomInspectorSection: View {
    @ObservedObject var store: HomeStore
    let room: HomeRoom

    @State private var nameText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pièce").font(.headline)

            InspectorTextFieldRow(label: "Nom", text: $nameText) {
                let trimmed = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
                let nextName: String? = trimmed.isEmpty ? nil : trimmed
                store.apply("Renommer la pièce") { doc in
                    try doc.renameRoom(id: room.id, name: nextName)
                }
            }

            InspectorReadOnlyRow(
                label: "Aire",
                value: PlanFormatters.areaM2(Polygon2D.area(room.points))
            )
        }
        .onAppear { nameText = room.name ?? "" }
        .onChange(of: room) { _, newRoom in nameText = newRoom.name ?? "" }
    }
}

/// The value is written only when the edition ends (Entrée or perte de focus), so typing "120" is one undo step.
private struct InspectorTextFieldRow: View {
    let label: String
    @Binding var text: String
    let onCommit: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            TextField("", text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 120)
                .multilineTextAlignment(.trailing)
                .focused($isFocused)
                .onSubmit(onCommit)
                .onChange(of: isFocused) { wasFocused, focused in
                    if wasFocused, !focused {
                        onCommit()
                    }
                }
        }
    }
}

private struct InspectorReadOnlyRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.callout.monospacedDigit())
        }
    }
}
#endif
