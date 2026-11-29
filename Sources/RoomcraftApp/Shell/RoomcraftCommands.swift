#if os(macOS)
import SwiftUI

/// Menu bar commands for File, Edit, Plan, Vue 3D, and Window switching.
struct RoomcraftCommands: Commands {
    @ObservedObject var coordinator: AppCoordinator
    @FocusedValue(\.planActions) private var planActions
    @FocusedValue(\.furnitureEditorActions) private var furnitureEditorActions
    @FocusedValue(\.view3DActions) private var view3DActions
    @Environment(\.openWindow) private var openWindow

    private static let planTools: [(raw: String, title: String)] = [
        ("select", "Sélection"),
        ("hand", "Main"),
        ("wall", "Murs"),
        ("room", "Pièces"),
        ("dimension", "Cotes"),
        ("text", "Textes"),
    ]

    private static let view3DModes: [(raw: String, title: String)] = [
        ("aerial", "Aérienne"),
        ("top", "Dessus"),
        ("front", "Face"),
        ("walk", "Visite"),
    ]

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nouveau") {
                coordinator.newPlan()
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("Ouvrir...") {
                coordinator.openFileWithPanel()
            }
            .keyboardShortcut("o", modifiers: .command)

            Menu("Ouvrir récent") {
                if coordinator.recentURLs.isEmpty {
                    Button("Aucun document récent") {}
                        .disabled(true)
                } else {
                    ForEach(coordinator.recentURLs, id: \.path) { url in
                        Button(url.lastPathComponent) {
                            coordinator.openPlanSafely(url: url)
                        }
                    }
                }
                Divider()
                Button("Effacer le menu") {
                    coordinator.clearRecents()
                }
                .disabled(coordinator.recentURLs.isEmpty)
            }
        }

        CommandGroup(replacing: .saveItem) {
            Button("Fermer la fenêtre") {
                coordinator.closeKeyWindow()
            }
            .keyboardShortcut("w", modifiers: .command)
            .disabled(!coordinator.hasKeyWindow)

            Button("Fermer le document") {
                coordinator.closeActiveDocument()
            }
            .keyboardShortcut("w", modifiers: [.command, .shift])
            .disabled(!coordinator.hasActiveStore)

            Divider()

            Button("Enregistrer") {
                Task { await coordinator.saveActiveDocument() }
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!coordinator.hasActiveStore)

            Button("Enregistrer sous...") {
                Task { await coordinator.saveActiveDocumentAs() }
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(!coordinator.hasActiveStore)

            Divider()

            Button("Exporter en OBJ...") {
                Task { await coordinator.exportActiveDocumentAsOBJ() }
            }
            .disabled(!coordinator.hasActiveStore)
        }

        CommandGroup(replacing: .undoRedo) {
            Button(undoTitle) {
                coordinator.performUndo(furnitureEditorActions: furnitureEditorActions)
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!canUndo)

            Button(redoTitle) {
                coordinator.performRedo(furnitureEditorActions: furnitureEditorActions)
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!canRedo)
        }

        CommandGroup(replacing: .pasteboard) {
            Button("Couper") {
                coordinator.performCut(planActions: planActions)
            }
            .keyboardShortcut("x", modifiers: .command)
            .disabled(!canCutOrCopy)

            Button("Copier") {
                coordinator.performCopy(planActions: planActions)
            }
            .keyboardShortcut("c", modifiers: .command)
            .disabled(!canCutOrCopy)

            Button("Coller") {
                coordinator.performPaste(planActions: planActions)
            }
            .keyboardShortcut("v", modifiers: .command)
            .disabled(!canPaste)

            Button("Dupliquer") {
                planActions?.duplicate()
            }
            .keyboardShortcut("d", modifiers: .command)
            .disabled(coordinator.isEditingText || planActions == nil || (planActions?.selectionCount ?? 0) == 0)

            Button("Supprimer") {
                coordinator.performDelete(planActions: planActions)
            }
            .disabled(!canDelete)

            Divider()

            Button("Tout sélectionner") {
                coordinator.performSelectAll(planActions: planActions)
            }
            .keyboardShortcut("a", modifiers: .command)
            .disabled(!canSelectAll)

            Divider()

            Button("Grouper") {
                planActions?.group()
            }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(coordinator.isEditingText || !(planActions?.canGroup ?? false))

            Button("Dissocier") {
                planActions?.ungroup()
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(coordinator.isEditingText || !(planActions?.canUngroup ?? false))

            Divider()

            Button("Modifier...") {
                planActions?.modify()
            }
            .disabled(planActions == nil || (planActions?.selectionCount ?? 0) != 1)

            Button("Pivoter de 90°") {
                planActions?.rotate90()
            }
            .disabled(planActions == nil || (planActions?.selectionCount ?? 0) == 0)

            Button("Modifier ce meuble") {
                planActions?.editRecipe()
            }
            .disabled(!(planActions?.canEditRecipe ?? false))
        }

        CommandMenu("Mobilier") {
            Button("Nouveau meuble...") {
                openForActive(.furniture)
            }
            .keyboardShortcut("4", modifiers: .command)
            .disabled(!coordinator.hasActiveStore)

            Button("Modifier le meuble...") {
                planActions?.editRecipe()
            }
            .disabled(!(planActions?.canEditRecipe ?? false))

            Divider()

            Button("Modifier...") {
                planActions?.modify()
            }
            .keyboardShortcut("e", modifiers: .command)
            .disabled(planActions == nil || (planActions?.selectionCount ?? 0) == 0)

            Button("Pivoter de 90 degrés") {
                planActions?.rotate90()
            }
            .disabled(planActions == nil || (planActions?.selectionCount ?? 0) == 0)

            Divider()

            Button("Grouper") {
                planActions?.group()
            }
            .disabled(coordinator.isEditingText || !(planActions?.canGroup ?? false))

            Button("Dissocier") {
                planActions?.ungroup()
            }
            .disabled(coordinator.isEditingText || !(planActions?.canUngroup ?? false))
        }

        CommandMenu("Plan") {
            ForEach(Self.planTools, id: \.raw) { tool in
                planToolToggle(tool.title, raw: tool.raw)
            }

            Divider()

            Button("Zoom avant") {
                if let planActions {
                    planActions.zoomIn()
                } else {
                    view3DActions?.zoomIn()
                }
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(planActions == nil && view3DActions == nil)

            Button("Zoom arrière") {
                if let planActions {
                    planActions.zoomOut()
                } else {
                    view3DActions?.zoomOut()
                }
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(planActions == nil && view3DActions == nil)

            Button("Ajuster à la fenêtre") {
                planActions?.zoomToFit()
            }
            .keyboardShortcut("0", modifiers: .command)
            .disabled(planActions == nil)
        }

        CommandMenu("Vue 3D") {
            ForEach(Self.view3DModes, id: \.raw) { mode in
                view3DModeToggle(mode.title, raw: mode.raw)
            }

            Divider()

            Toggle("Afficher les plafonds", isOn: Binding(
                get: { view3DActions?.ceilingsVisible ?? false },
                set: { _ in view3DActions?.toggleCeilings() }
            ))
            .disabled(view3DActions == nil)

            Divider()

            Menu("Points de vue") {
                Button("Enregistrer ce point de vue...") {
                    view3DActions?.saveViewpoint()
                }
                .disabled(view3DActions == nil)

                Divider()

                if let viewpoints = view3DActions?.viewpoints, !viewpoints.isEmpty {
                    ForEach(viewpoints, id: \.id) { vp in
                        Button(vp.name) {
                            view3DActions?.goToViewpoint(vp.id)
                        }
                    }
                } else {
                    Button("Aucun point de vue enregistré") {}
                        .disabled(true)
                }
            }
            .disabled(view3DActions == nil)

            Divider()

            Button("Réinitialiser la vue") {
                view3DActions?.resetView()
            }
            .disabled(view3DActions == nil)

            Button("Zoom avant") {
                view3DActions?.zoomIn()
            }
            .disabled(view3DActions == nil)

            Button("Zoom arrière") {
                view3DActions?.zoomOut()
            }
            .disabled(view3DActions == nil)
        }

        CommandGroup(before: .windowList) {
            Button("Plan 2D") {
                openForActive(.plan)
            }
            .keyboardShortcut("1", modifiers: .command)
            .disabled(!coordinator.hasActiveStore)

            Button("Vue 3D") {
                openForActive(.orbit)
            }
            .keyboardShortcut("2", modifiers: .command)
            .disabled(!coordinator.hasActiveStore)

            Button("Promenade") {
                openForActive(.walk)
            }
            .keyboardShortcut("3", modifiers: .command)
            .disabled(!coordinator.hasActiveStore)

            Button("Nouveau meuble") {
                openForActive(.furniture)
            }
            .disabled(!coordinator.hasActiveStore)

            Divider()
        }

        CommandGroup(replacing: .help) {
            Button("Raccourcis clavier et gestes") {
                openWindow(id: "shortcuts")
            }
            .keyboardShortcut("?", modifiers: [.command, .shift])
        }
    }

    private var canCutOrCopy: Bool {
        if coordinator.isEditingText { return true }
        return (planActions?.selectionCount ?? 0) > 0
    }

    private var canPaste: Bool {
        if coordinator.isEditingText { return true }
        return planActions?.canPaste ?? false
    }

    private var canDelete: Bool {
        if coordinator.isEditingText { return true }
        return (planActions?.selectionCount ?? 0) > 0
    }

    private var canSelectAll: Bool {
        if coordinator.isEditingText { return true }
        return planActions != nil
    }

    // Cmd-Z goes to the focused text field first, then to the furniture editor, then to the document.
    private var canUndo: Bool {
        if coordinator.isEditingText { return true }
        if let furnitureEditorActions { return furnitureEditorActions.canUndo }
        return coordinator.activeCanUndo
    }

    private var canRedo: Bool {
        if coordinator.isEditingText { return true }
        if let furnitureEditorActions { return furnitureEditorActions.canRedo }
        return coordinator.activeCanRedo
    }

    private var undoTitle: String {
        if coordinator.isEditingText || furnitureEditorActions != nil {
            return "Annuler"
        }
        if let label = coordinator.activeUndoLabel, !label.isEmpty {
            return "Annuler \(label)"
        }
        return "Annuler"
    }

    private var redoTitle: String {
        if coordinator.isEditingText || furnitureEditorActions != nil {
            return "Rétablir"
        }
        if let label = coordinator.activeRedoLabel, !label.isEmpty {
            return "Rétablir \(label)"
        }
        return "Rétablir"
    }

    private func planToolToggle(_ title: String, raw: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { planActions?.currentTool == raw },
            set: { isOn in
                if isOn {
                    planActions?.setTool(raw)
                }
            }
        ))
        .disabled(planActions == nil)
    }

    private func view3DModeToggle(_ title: String, raw: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { view3DActions?.currentMode == raw },
            set: { isOn in
                if isOn {
                    view3DActions?.setMode(raw)
                }
            }
        ))
        .disabled(view3DActions == nil)
    }

    private func openForActive(_ kind: RoomcraftWindowKind) {
        guard let storeId = StoreRegistry.shared.activeStore?.id else { return }
        coordinator.openWindow(kind: kind, target: WindowTarget(storeId: storeId))
    }
}
#endif
