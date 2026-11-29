#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

struct FurnitureEditorView: View {
    @ObservedObject var store: HomeStore
    var pieceId: String?

    @StateObject private var model: FurnitureEditorModel
    @StateObject private var snapshotBridge = FurnitureSnapshotBridge()

    @State private var showCabinetSheet = false
    @State private var showTableSheet = false

    init(store: HomeStore, pieceId: String?) {
        self.store = store
        self.pieceId = pieceId
        _model = StateObject(wrappedValue: FurnitureEditorModel(pieceId: pieceId, document: store.document))
    }

    var body: some View {
        Group {
            if model.isImportedReadOnly {
                VStack {
                    Spacer()
                    Text("Ce meuble ne vient pas de Roomcraft (modèle importé) : il ne peut pas être modifié ici.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(32)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                editorContent
            }
        }
        .frame(minWidth: 960, minHeight: 620)
        .background(WindowRootProbe(snapshotBridge: snapshotBridge))
        .onAppear {
            let bridge = snapshotBridge
            store.snapshotProviders[.furniture] = {
                bridge.captureWindowImage()
            }
        }
        .onDisappear {
            store.snapshotProviders[.furniture] = nil
        }
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            toolbarBar
            Divider()

            if let errorMessage = model.errorMessage {
                HStack(spacing: 8) {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.white)
                    Spacer()
                    Button("Fermer") {
                        model.errorMessage = nil
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.red.opacity(0.88))
            }

            HStack(spacing: 0) {
                FurniturePartsListView(model: model)
                Divider()
                FurnitureCenterPreviewPane(model: model, snapshotBridge: snapshotBridge)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                FurnitureInspectorView(model: model)
            }
        }
        .sheet(isPresented: $showCabinetSheet) {
            CabinetTemplateSheet(
                initialName: model.recipe.name,
                useMillimeters: model.useMillimeters
            ) { newRecipe in
                model.applyTemplate(newRecipe)
            }
        }
        .sheet(isPresented: $showTableSheet) {
            TableTemplateSheet(
                initialName: model.recipe.name,
                useMillimeters: model.useMillimeters
            ) { newRecipe in
                model.applyTemplate(newRecipe)
            }
        }
    }

    private var toolbarBar: some View {
        HStack(spacing: 12) {
            TextField(
                "Nom du meuble",
                text: Binding(
                    get: { model.recipe.name },
                    set: { model.setRecipeName($0) }
                )
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 200)

            HStack(spacing: 4) {
                Button("Annuler") {
                    model.undo()
                }
                .disabled(!model.canUndo)
                .keyboardShortcut("z", modifiers: .command)

                Button("Rétablir") {
                    model.redo()
                }
                .disabled(!model.canRedo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            Toggle("mm", isOn: $model.useMillimeters)
                .toggleStyle(.checkbox)

            Menu("Modèles") {
                Button("Armoire…") {
                    showCabinetSheet = true
                }
                Button("Table…") {
                    showTableSheet = true
                }
            }

            Spacer()

            Button(model.activePieceId == nil ? "Placer dans le plan" : "Mettre à jour le meuble") {
                Task {
                    await model.placeOrUpdate(in: store)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isSaving || model.recipe.parts.isEmpty)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct WindowRootProbe: NSViewRepresentable {
    let snapshotBridge: FurnitureSnapshotBridge

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            snapshotBridge.rootView = view.window?.contentView ?? view.superview
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            snapshotBridge.rootView = nsView.window?.contentView ?? nsView.superview
        }
    }
}
#endif
