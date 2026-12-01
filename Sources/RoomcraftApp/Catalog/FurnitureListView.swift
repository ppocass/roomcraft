#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

/// Left panel of the Plan window: furniture library or list of the pieces of the plan (like the furniture table of
/// Sweet Home 3D, under its catalog).
struct PlanLeftPanel: View {
    @ObservedObject var store: HomeStore
    var onAdd: (CatalogPiece) -> Void
    @AppStorage("plan.leftPanelTab") private var tab = "catalog"

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("Bibliothèque").tag("catalog")
                Text("Dans le plan (\(store.snapshot.pieces.count))").tag("list")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 10)
            .padding(.top, 8)
            if tab == "list" {
                FurnitureListView(store: store)
            } else {
                CatalogPanelView(store: store, onAdd: onAdd)
            }
        }
        .frame(minWidth: 260, idealWidth: 310, maxWidth: 420)
    }
}

/// Every piece of the plan in a sortable table; selection shared with the plan and the 3D view.
struct FurnitureListView: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var prefs = AppPreferences.shared
    @State private var sortOrder = [KeyPathComparator(\Row.name)]
    @State private var filter = ""

    struct Row: Identifiable {
        let id: String
        let name: String
        let width: Double
        let depth: Double
        let height: Double
        let elevation: Double
        let visible: Bool
        let level: String
        let kind: HomePieceKind
    }

    private var rows: [Row] {
        let levels = Dictionary(store.snapshot.levels.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let needle = CatalogSearch.normalize(filter)
        return store.snapshot.pieces
            .map { piece in
                Row(id: piece.id, name: piece.name ?? "Sans nom", width: piece.width, depth: piece.depth,
                    height: piece.height, elevation: piece.elevation, visible: piece.visible,
                    level: piece.level.flatMap { levels[$0] } ?? "", kind: piece.kind)
            }
            .filter { needle.isEmpty || CatalogSearch.normalize($0.name).contains(needle) }
            .sorted(using: sortOrder)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal.decrease").foregroundStyle(.secondary)
                TextField("Filtrer par nom", text: $filter).textFieldStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(nsColor: .separatorColor)))
            .padding(10)

            Table(rows, selection: selectionBinding, sortOrder: $sortOrder) {
                TableColumn("Nom", value: \.name) { row in
                    HStack(spacing: 4) {
                        Image(systemName: icon(row.kind)).foregroundStyle(.secondary).frame(width: 14)
                        Text(row.name).lineLimit(1).opacity(row.visible ? 1 : 0.45)
                    }
                }
                .width(min: 90, ideal: 130)
                TableColumn("L", value: \.width) { Text(prefs.format($0.width)).monospacedDigit() }
                    .width(min: 44, ideal: 56)
                TableColumn("P", value: \.depth) { Text(prefs.format($0.depth)).monospacedDigit() }
                    .width(min: 44, ideal: 56)
                TableColumn("H", value: \.height) { Text(prefs.format($0.height)).monospacedDigit() }
                    .width(min: 44, ideal: 56)
                TableColumn("Visible") { row in
                    Toggle("", isOn: Binding(
                        get: { row.visible },
                        set: { setVisible(row, $0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.checkbox)
                }
                .width(44)
            }
            .contextMenu(forSelectionType: String.self) { ids in
                if ids.count == 1, let id = ids.first {
                    Button("Modifier...") { store.editRequest = id }
                }
                if !ids.isEmpty {
                    Button("Supprimer") { delete(ids) }
                }
            } primaryAction: { ids in
                if let id = ids.first { store.editRequest = id }
            }
            .onDeleteCommand { delete(store.selection) }

            Text("\(rows.count) meuble\(rows.count > 1 ? "s" : "") · double-clic pour modifier")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
    }

    private var selectionBinding: Binding<Set<String>> {
        Binding(
            get: { store.selection.intersection(Set(store.snapshot.pieces.map(\.id))) },
            set: { store.selection = $0 }
        )
    }

    private func icon(_ kind: HomePieceKind) -> String {
        switch kind {
        case .doorOrWindow: return "door.left.hand.open"
        case .light: return "lightbulb"
        case .shelfUnit: return "books.vertical"
        case .furniture: return "sofa"
        }
    }

    private func setVisible(_ row: Row, _ visible: Bool) {
        let id = row.id
        store.apply(visible ? "Afficher \(row.name)" : "Masquer \(row.name)") { doc in
            try doc.updateElement(id: id) { el in
                el.setAttribute("visible", visible ? "true" : "false")
            }
        }
    }

    private func delete(_ ids: Set<String>) {
        let list = Array(ids)
        guard !list.isEmpty else { return }
        store.apply(list.count == 1 ? "Supprimer" : "Supprimer \(list.count) meubles") { doc in
            try doc.deleteElements(list)
        }
    }
}
#endif
