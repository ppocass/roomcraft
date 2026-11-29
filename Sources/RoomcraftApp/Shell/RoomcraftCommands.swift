#if os(macOS)
import SwiftUI

/// Menu bar commands for File, Edit (Undo/Redo), and Window switching.
struct RoomcraftCommands: Commands {
    @ObservedObject var coordinator: AppCoordinator

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Ouvrir...") {
                coordinator.openFileWithPanel()
            }
            .keyboardShortcut("o", modifiers: .command)
        }

        CommandGroup(replacing: .saveItem) {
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

            Button("Fermer le document") {
                coordinator.closeActiveDocument()
            }
            .disabled(!coordinator.hasActiveStore)
        }

        CommandGroup(replacing: .undoRedo) {
            Button(undoTitle) {
                StoreRegistry.shared.activeStore?.undo()
            }
            .keyboardShortcut("z", modifiers: .command)
            .disabled(!coordinator.activeCanUndo)

            Button(redoTitle) {
                StoreRegistry.shared.activeStore?.redo()
            }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!coordinator.activeCanRedo)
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
            .keyboardShortcut("4", modifiers: .command)
            .disabled(!coordinator.hasActiveStore)

            Divider()
        }
    }

    private var undoTitle: String {
        if let label = coordinator.activeUndoLabel, !label.isEmpty {
            return "Annuler \(label)"
        }
        return "Annuler"
    }

    private var redoTitle: String {
        if let label = coordinator.activeRedoLabel, !label.isEmpty {
            return "Rétablir \(label)"
        }
        return "Rétablir"
    }

    private func openForActive(_ kind: RoomcraftWindowKind) {
        guard let storeId = StoreRegistry.shared.activeStore?.id else { return }
        coordinator.openWindow(kind: kind, target: WindowTarget(storeId: storeId))
    }
}
#endif
