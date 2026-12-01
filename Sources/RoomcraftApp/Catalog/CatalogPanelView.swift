#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

/// Left panel of the Plan window: the furniture library (Sweet Home 3D catalogs, 1511 pieces).
/// Search (French + English, accents ignored, synonyms), shelves (favorites, recents, categories), filters,
/// one click downloads a piece that is not on the Mac yet, double click or drag onto the plan adds it.
struct CatalogPanelView: View {
    @ObservedObject var store: HomeStore
    @ObservedObject private var catalog = CatalogStore.shared
    /// Adds the piece at a good place of the plan (center of the view or selected room), chosen by the Plan window.
    var onAdd: (CatalogPiece) -> Void

    enum Shelf: Hashable {
        case all, favorites, recents, inHome, category(String)
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case name = "Nom", size = "Taille", recent = "Nouveautés"
        var id: String { rawValue }
    }

    @State private var query = ""
    @State private var shelf: Shelf = .all
    @State private var onlyLocal = false
    @State private var library: String?
    @State private var sort: SortOrder = .name
    @State private var selectedId: String?
    @State private var showLibraries = false
    @FocusState private var searchFocused: Bool

    private let columns = [GridItem(.adaptive(minimum: 86, maximum: 120), spacing: 8)]

    var body: some View {
        VStack(spacing: 0) {
            if catalog.index == nil {
                missingCatalog
            } else {
                header
                Divider()
                results
                Divider()
                footer
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showLibraries) {
            CatalogLibrariesSheet { showLibraries = false }
        }
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Chercher un meuble (canapé, lit, fenêtre…)", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onSubmit {
                        if let first = visiblePieces.first { select(first) }
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Effacer la recherche")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color(nsColor: .separatorColor)))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    chip("Tout", .all, count: nil)
                    if !catalog.favorites.isEmpty {
                        chip("Favoris", .favorites, count: catalog.favorites.count, systemImage: "star.fill")
                    }
                    if !catalog.recents.isEmpty {
                        chip("Récents", .recents, count: nil, systemImage: "clock")
                    }
                    if !inHomeIds.isEmpty {
                        chip("Dans ce plan", .inHome, count: inHomeIds.count, systemImage: "house")
                    }
                    ForEach(categories) { cat in
                        chip(cat.name, .category(cat.name), count: cat.count)
                    }
                }
                .padding(.vertical, 1)
            }

            HStack(spacing: 8) {
                Text(countText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("Sur le Mac", isOn: $onlyLocal)
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .help("Ne montrer que les meubles déjà téléchargés (utilisables sans internet)")
                Menu {
                    Picker("Trier par", selection: $sort) {
                        ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Bibliothèque", selection: $library) {
                        Text("Toutes les bibliothèques").tag(String?.none)
                        ForEach(catalog.libraries) { lib in
                            Text("\(lib.name) (\(lib.count))").tag(Optional(lib.key))
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Trier et filtrer")
            }
        }
        .padding(10)
    }

    private func chip(_ title: String, _ value: Shelf, count: Int?, systemImage: String? = nil) -> some View {
        let isOn = shelf == value
        return Button {
            shelf = value
        } label: {
            HStack(spacing: 3) {
                if let systemImage { Image(systemName: systemImage).font(.caption2) }
                Text(title)
                if let count { Text("\(count)").foregroundStyle(isOn ? Color.white.opacity(0.8) : Color.secondary) }
            }
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(isOn ? Color.accentColor : Color(nsColor: .quaternaryLabelColor).opacity(0.5)))
            .foregroundStyle(isOn ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Results

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if visiblePieces.isEmpty {
                    emptyState.padding(.top, 40)
                } else {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 10, pinnedViews: [.sectionHeaders]) {
                        ForEach(sections) { section in
                            Section {
                                ForEach(section.pieces) { piece in
                                    tile(piece)
                                }
                            } header: {
                                sectionHeader(section.title, count: section.pieces.count)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
            }
            .onChange(of: shelf) { _, _ in
                if let first = sections.first?.title { proxy.scrollTo(first, anchor: .top) }
            }
        }
    }

    private func sectionHeader(_ title: String, count: Int) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Text("\(count)").font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 2)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.96))
        .id(title)
    }

    private func tile(_ piece: CatalogPiece) -> some View {
        CatalogTile(
            piece: piece,
            icon: catalog.icon(for: piece),
            state: catalog.state(of: piece),
            isSelected: selectedId == piece.id,
            isFavorite: catalog.favorites.contains(piece.id)
        )
        .onTapGesture(count: 2) {
            select(piece)
            onAdd(piece)
        }
        .onTapGesture {
            select(piece)
            if !catalog.isLocal(piece) {
                Task { await catalog.download(piece) }
            }
        }
        .draggable(CatalogDrag.payload(piece)) {
            CatalogTile(piece: piece, icon: catalog.icon(for: piece), state: .available, isSelected: false,
                        isFavorite: false)
                .frame(width: 90)
        }
        .contextMenu { contextMenu(piece) }
        .help("\(piece.name.fr)\n\(piece.dimensionsText)\n\(piece.creator) · \(piece.license)")
    }

    @ViewBuilder
    private func contextMenu(_ piece: CatalogPiece) -> some View {
        Button("Ajouter au plan") { onAdd(piece) }
        if catalog.isLocal(piece) {
            if !piece.bundled {
                Button("Supprimer du Mac") { catalog.removeDownload(piece) }
            }
        } else {
            Button("Télécharger (\(piece.sizeText))") { Task { await catalog.download(piece) } }
        }
        Divider()
        Button(catalog.favorites.contains(piece.id) ? "Retirer des favoris" : "Ajouter aux favoris") {
            catalog.toggleFavorite(piece)
        }
        Button("Chercher des meubles semblables") {
            query = piece.category.fr
            shelf = .all
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sofa").font(.largeTitle).foregroundStyle(.tertiary)
            Text(query.isEmpty ? "Rien ici pour l'instant." : "Aucun meuble pour « \(query) ».")
                .foregroundStyle(.secondary)
            if onlyLocal {
                Button("Montrer aussi les meubles à télécharger") { onlyLocal = false }
                    .buttonStyle(.link)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let piece = selectedId.flatMap(catalog.piece) {
                detail(piece)
            }
            HStack {
                Button {
                    showLibraries = true
                } label: {
                    Label("Bibliothèques", systemImage: "books.vertical")
                }
                .buttonStyle(.borderless)
                .help("Télécharger ou supprimer des bibliothèques entières, auteurs et licences")
                Spacer()
                if !catalog.downloading.isEmpty {
                    ProgressView().controlSize(.small)
                    Text("\(catalog.downloading.count) en cours").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(10)
    }

    private func detail(_ piece: CatalogPiece) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CatalogIconView(icon: catalog.icon(for: piece))
                .frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(piece.name.fr).font(.headline).lineLimit(2)
                    Spacer(minLength: 4)
                    Button {
                        catalog.toggleFavorite(piece)
                    } label: {
                        Image(systemName: catalog.favorites.contains(piece.id) ? "star.fill" : "star")
                            .foregroundStyle(catalog.favorites.contains(piece.id) ? Color.yellow : Color.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Favori")
                }
                Text(piece.dimensionsText).font(.caption).monospacedDigit()
                Text("\(piece.category.fr) · \(piece.creator) · \(piece.license)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 8) {
                    switch catalog.state(of: piece) {
                    case .available:
                        Button("Ajouter au plan") { onAdd(piece) }
                            .controlSize(.small)
                            .buttonStyle(.borderedProminent)
                    case .downloading:
                        ProgressView().controlSize(.small)
                        Text("Téléchargement…").font(.caption)
                    case .remote:
                        Button("Télécharger (\(piece.sizeText))") { Task { await catalog.download(piece) } }
                            .controlSize(.small)
                        Button("Ajouter") { onAdd(piece) }
                            .controlSize(.small)
                            .help("Télécharge le meuble puis l'ajoute au plan")
                    case .failed(let why):
                        Button("Réessayer") { Task { await catalog.download(piece) } }
                            .controlSize(.small)
                        Text(why).font(.caption2).foregroundStyle(.red).lineLimit(2)
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }

    private var missingCatalog: some View {
        VStack(spacing: 12) {
            Image(systemName: "books.vertical").font(.largeTitle).foregroundStyle(.tertiary)
            Text(catalog.loadError ?? "Catalogue absent").multilineTextAlignment(.center).foregroundStyle(.secondary)
            if catalog.isInstallingBase {
                ProgressView()
            } else {
                Button("Télécharger le catalogue (6 Mo)") { Task { await catalog.installBase() } }
            }
        }
        .padding(20)
        .frame(maxHeight: .infinity)
    }

    // MARK: - Data

    private func select(_ piece: CatalogPiece) {
        selectedId = piece.id
    }

    private var inHomeIds: Set<String> {
        _ = store.revision
        return store.document.catalogIdsInHome
    }

    struct CategoryCount: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    struct ShelfSection: Identifiable {
        let title: String
        let pieces: [CatalogPiece]
        var id: String { title }
    }

    private var categories: [CategoryCount] {
        var counts: [String: Int] = [:]
        for piece in catalog.pieces { counts[piece.category.fr, default: 0] += 1 }
        return counts.map { CategoryCount(name: $0.key, count: $0.value) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.name < $1.name }
    }

    private var visiblePieces: [CatalogPiece] {
        let hasQuery = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var list = catalog.searchIndex.search(query)
        switch shelf {
        case .all: break
        case .favorites: list = list.filter { catalog.favorites.contains($0.id) }
        case .recents:
            let order = Dictionary(uniqueKeysWithValues: catalog.recents.enumerated().map { ($1, $0) })
            list = list.filter { order[$0.id] != nil }
            if !hasQuery { return list.sorted { order[$0.id, default: 0] < order[$1.id, default: 0] } }
        case .inHome:
            let ids = inHomeIds
            list = list.filter { ids.contains($0.id) }
        case .category(let name): list = list.filter { $0.category.fr == name }
        }
        if onlyLocal { list = list.filter { catalog.isLocal($0) } }
        if let library { list = list.filter { $0.library == library } }
        if !hasQuery {
            switch sort {
            case .name: break
            case .size: list.sort { $0.width * $0.depth > $1.width * $1.depth }
            case .recent: list.sort { ($0.creationDate ?? 0) > ($1.creationDate ?? 0) }
            }
        }
        return list
    }

    private var sections: [ShelfSection] {
        let list = visiblePieces
        let hasQuery = !query.trimmingCharacters(in: .whitespaces).isEmpty
        if hasQuery { return [ShelfSection(title: "Résultats", pieces: list)] }
        switch shelf {
        case .favorites: return [ShelfSection(title: "Favoris", pieces: list)]
        case .recents: return [ShelfSection(title: "Récents", pieces: list)]
        case .inHome: return [ShelfSection(title: "Déjà dans ce plan", pieces: list)]
        case .category(let name): return [ShelfSection(title: name, pieces: list)]
        case .all:
            var byCategory: [String: [CatalogPiece]] = [:]
            for piece in list { byCategory[piece.category.fr, default: []].append(piece) }
            return categories.compactMap { cat in
                byCategory[cat.name].map { ShelfSection(title: cat.name, pieces: $0) }
            }
        }
    }

    private var countText: String {
        let n = visiblePieces.count
        return n <= 1 ? "\(n) meuble" : "\(n) meubles"
    }
}

/// One cell of the grid: icon, name, size, download badge.
struct CatalogTile: View {
    let piece: CatalogPiece
    let icon: NSImage?
    let state: CatalogStore.PieceState
    let isSelected: Bool
    let isFavorite: Bool

    var body: some View {
        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                CatalogIconView(icon: icon)
                    .frame(width: 64, height: 64)
                    .opacity(state == .available ? 1 : 0.75)
                    .frame(maxWidth: .infinity)
                badge
            }
            Text(piece.name.fr)
                .font(.caption)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 28, alignment: .top)
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .overlay(alignment: .topLeading) {
            if isFavorite {
                Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(.yellow).padding(5)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var badge: some View {
        switch state {
        case .available:
            EmptyView()
        case .remote:
            Image(systemName: "icloud.and.arrow.down")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(3)
                .background(Circle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.9)))
        case .downloading:
            ProgressView().controlSize(.mini)
                .padding(3)
                .background(Circle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.9)))
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        }
    }
}

struct CatalogIconView: View {
    let icon: NSImage?

    var body: some View {
        if let icon {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        } else {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color(nsColor: .quaternaryLabelColor))
                .overlay(Image(systemName: "cube").foregroundStyle(.secondary))
        }
    }
}

/// Libraries: download or remove a whole library, sizes, authors and licenses.
struct CatalogLibrariesSheet: View {
    @ObservedObject private var catalog = CatalogStore.shared
    var onClose: () -> Void
    @State private var showLicense = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Bibliothèques de meubles").font(.title2.weight(.semibold))
            Text("Les modèles viennent des bibliothèques gratuites de Sweet Home 3D. Un meuble se télécharge tout seul quand on clique dessus ; ici on peut prendre une bibliothèque entière pour l'avoir sans internet.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                ForEach(catalog.libraries) { lib in
                    row(lib)
                    Divider()
                }
            }
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))

            DisclosureGroup("Licences et auteurs", isExpanded: $showLicense) {
                ScrollView {
                    Text(catalog.licenseText() ?? "Chaque meuble indique son auteur et sa licence dans le panneau.")
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 160)
            }

            HStack {
                Spacer()
                Button("Fermer", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    private func row(_ lib: CatalogLibrary) -> some View {
        let local = catalog.localCount(library: lib.key)
        let megabytes = Double(lib.bytes) / 1_000_000
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(lib.name).font(.body.weight(.medium))
                Text("\(lib.count) meubles · \(String(format: "%.0f", max(1, megabytes))) Mo · \(lib.license)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if lib.bundled {
                Label("Inclus", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else if let progress = catalog.bulkProgress[lib.key] {
                ProgressView(value: Double(progress.done), total: Double(max(1, progress.total)))
                    .frame(width: 90)
                Text("\(progress.done)/\(progress.total)").font(.caption).monospacedDigit()
                Button("Arrêter") { catalog.cancelLibraryDownload(lib.key) }
                    .controlSize(.small)
            } else {
                Text(local == lib.count ? "Sur le Mac" : "\(local)/\(lib.count) sur le Mac")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if local < lib.count {
                    Button("Tout télécharger") { Task { await catalog.downloadLibrary(lib.key) } }
                        .controlSize(.small)
                }
                if local > 0 {
                    Button("Supprimer") { catalog.removeLibrary(lib.key) }
                        .controlSize(.small)
                        .help("Libère la place ; les meubles déjà posés dans les plans restent dedans")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}
#endif
