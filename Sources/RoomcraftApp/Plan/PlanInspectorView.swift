#if os(macOS)
import SwiftUI
import RoomcraftCore

struct PlanInspectorView: View {
    @ObservedObject var store: HomeStore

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
                    try doc.updateElement(id: piece.id) { el in
                        el.setAttribute("elevation", sh3dNumber(val))
                    }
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

    private var sideLabel: String {
        side == .left ? "gauche" : "droite"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(title, isOn: Binding(
                get: { baseboard != nil },
                set: { enabled in
                    if enabled {
                        let created = baseboard ?? HomeBaseboard(thickness: 1.5, height: 8.0, color: 0xFFFFFFFF)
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
                            get: { PlanFormatters.color(fromARGB: bb.color) },
                            set: { newColor in
                                let argb = PlanFormatters.argb(from: newColor)
                                guard argb != bb.color else { return }
                                let updated = HomeBaseboard(thickness: bb.thickness, height: bb.height, color: argb, texture: bb.texture)
                                store.apply("Couleur plinthe \(sideLabel)") { doc in
                                    try doc.setBaseboard(wallId: wallId, side: side, updated)
                                }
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
    }

    private func syncFields() {
        if let bb = baseboard {
            heightText = PlanFormatters.numberField(bb.height)
            thicknessText = PlanFormatters.numberField(bb.thickness)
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

private struct InspectorTextFieldRow: View {
    let label: String
    @Binding var text: String
    let onCommit: () -> Void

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
                .onSubmit(onCommit)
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
