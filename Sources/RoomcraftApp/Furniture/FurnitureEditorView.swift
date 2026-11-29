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
        .focusedSceneValue(\.furnitureEditorActions, currentFurnitureEditorActions)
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
        .onChange(of: store.revision) { _, _ in
            // The edited piece may have been deleted in the plan (or its creation undone with Cmd-Z).
            if let pieceId = model.activePieceId, store.document.home.element(id: pieceId) == nil {
                model.detachFromDocument(message: "Le meuble modifié n'existe plus dans le plan : « Placer dans le plan » en créera un nouveau.")
            }
        }
    }

    private var currentFurnitureEditorActions: FurnitureEditorCommandActions {
        FurnitureEditorCommandActions(
            canUndo: !model.isImportedReadOnly && model.canUndo,
            canRedo: !model.isImportedReadOnly && model.canRedo,
            undo: { model.undo() },
            redo: { model.redo() }
        )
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
                    set: { newName in
                        model.beginTextEditing(.recipeName)
                        model.setRecipeName(newName)
                    }
                )
            )
            .textFieldStyle(.roundedBorder)
            .frame(width: 200)
            .onSubmit { model.endTextEditing() }

            // Cmd-Z / Maj-Cmd-Z go through the menu bar (RoomcraftCommands), which routes them to the focused
            // text field, then to this editor, then to the plan.
            HStack(spacing: 4) {
                Button("Annuler") {
                    model.undo()
                }
                .disabled(!model.canUndo)
                .help("Annuler la dernière modification du meuble (Cmd-Z)")

                Button("Rétablir") {
                    model.redo()
                }
                .disabled(!model.canRedo)
                .help("Rétablir la modification annulée (Maj-Cmd-Z)")
            }

            Toggle("mm", isOn: $model.useMillimeters)
                .toggleStyle(.checkbox)
                .help("Afficher et saisir les cotes en millimètres")

            Menu("Modèles") {
                Button("Armoire…") {
                    showCabinetSheet = true
                }
                Button("Table…") {
                    showTableSheet = true
                }
            }
            .help("Partir d'un modèle d'armoire ou de table (remplace les pièces actuelles)")

            Spacer()

            Button(model.activePieceId == nil ? "Placer dans le plan" : "Mettre à jour le meuble") {
                Task {
                    await model.placeOrUpdate(in: store)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isSaving || model.recipe.parts.isEmpty)
            .help(model.activePieceId == nil
                  ? "Créer le meuble dans le plan"
                  : "Appliquer les modifications au meuble du plan")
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
