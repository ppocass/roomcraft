#if os(macOS)
import Foundation
import SwiftUI
import RoomcraftCore

@MainActor
final class FurnitureEditorModel: ObservableObject {
    @Published var activePieceId: String?
    @Published var recipe: FurnitureRecipe
    @Published var isImportedReadOnly: Bool = false
    @Published var selectedPartId: String?
    @Published var useMillimeters: Bool = false
    @Published var errorMessage: String?
    @Published var isSaving: Bool = false

    @Published private(set) var undoStack: [FurnitureRecipe] = []
    @Published private(set) var redoStack: [FurnitureRecipe] = []

    private let maxHistory = 100

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    var selectedPart: FurniturePart? {
        guard let selectedPartId else { return nil }
        return recipe.parts.first(where: { $0.id == selectedPartId })
    }

    init(pieceId: String?, document: Sh3dDocument) {
        self.activePieceId = pieceId
        if let pieceId {
            if let loaded = try? FurnitureBaking.recipe(pieceId: pieceId, in: document) {
                self.recipe = loaded
                self.selectedPartId = loaded.parts.first?.id
                self.isImportedReadOnly = false
            } else {
                self.recipe = FurnitureRecipe(name: "Nouveau meuble", parts: [])
                self.selectedPartId = nil
                self.isImportedReadOnly = true
            }
        } else {
            self.recipe = FurnitureRecipe(name: "Nouveau meuble", parts: [])
            self.selectedPartId = nil
            self.isImportedReadOnly = false
        }
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(recipe)
        if redoStack.count > maxHistory {
            redoStack.removeFirst(redoStack.count - maxHistory)
        }
        recipe = previous
        reconcileSelection()
        errorMessage = nil
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(recipe)
        if undoStack.count > maxHistory {
            undoStack.removeFirst(undoStack.count - maxHistory)
        }
        recipe = next
        reconcileSelection()
        errorMessage = nil
    }

    private func recordUndoAndApply(_ transform: (inout FurnitureRecipe) -> Void) {
        var next = recipe
        transform(&next)
        guard next != recipe else { return }
        undoStack.append(recipe)
        if undoStack.count > maxHistory {
            undoStack.removeFirst(undoStack.count - maxHistory)
        }
        redoStack.removeAll()
        recipe = next
        errorMessage = nil
    }

    private func reconcileSelection() {
        if let id = selectedPartId, recipe.parts.contains(where: { $0.id == id }) {
            return
        }
        selectedPartId = recipe.parts.first?.id
    }

    private func uniquePartId(prefix: String) -> String {
        let existing = Set(recipe.parts.map(\.id))
        var index = 1
        while existing.contains("\(prefix)-\(index)") {
            index += 1
        }
        return "\(prefix)-\(index)"
    }

    func setRecipeName(_ name: String) {
        recordUndoAndApply { $0.name = name }
    }

    func addBoard() {
        let id = uniquePartId(prefix: "planche")
        let number = recipe.parts.filter { $0.id.hasPrefix("planche-") }.count + 1
        let part = FurniturePart(
            id: id,
            name: "Planche \(number)",
            role: FurniturePartRole.body.rawValue,
            shape: .box(width: 60, height: 1.8, depth: 40),
            position: Vec3(x: 0, y: 0, z: 0),
            rotationY: 0,
            material: PartMaterial(color: "#D4A373", roughness: 0.6, metalness: 0)
        )
        recordUndoAndApply { $0.parts.append(part) }
        selectedPartId = id
    }

    func addCylinder() {
        let id = uniquePartId(prefix: "cylindre")
        let number = recipe.parts.filter { $0.id.hasPrefix("cylindre-") }.count + 1
        let part = FurniturePart(
            id: id,
            name: "Cylindre \(number)",
            role: FurniturePartRole.leg.rawValue,
            shape: .cylinder(radius: 2, height: 70, segments: 24),
            position: Vec3(x: 0, y: 0, z: 0),
            rotationY: 0,
            material: PartMaterial(color: "#8E8E93", roughness: 0.4, metalness: 0.5)
        )
        recordUndoAndApply { $0.parts.append(part) }
        selectedPartId = id
    }

    func duplicateSelected() {
        guard let selectedPartId,
              let index = recipe.parts.firstIndex(where: { $0.id == selectedPartId }) else { return }
        let original = recipe.parts[index]
        let newId = uniquePartId(prefix: original.id)
        var copy = original
        copy.id = newId
        copy.name = "\(original.name) (copie)"
        copy.position.x += 5.0
        recordUndoAndApply { $0.parts.insert(copy, at: index + 1) }
        self.selectedPartId = newId
    }

    func deleteSelected() {
        guard let selectedPartId,
              let index = recipe.parts.firstIndex(where: { $0.id == selectedPartId }) else { return }
        recordUndoAndApply { $0.parts.remove(at: index) }
        if recipe.parts.isEmpty {
            self.selectedPartId = nil
        } else {
            let nextIndex = min(index, recipe.parts.count - 1)
            self.selectedPartId = recipe.parts[nextIndex].id
        }
    }

    func updateSelectedPart(_ mutate: (inout FurniturePart) -> Void) {
        guard let selectedPartId,
              let index = recipe.parts.firstIndex(where: { $0.id == selectedPartId }) else { return }
        recordUndoAndApply { draft in
            mutate(&draft.parts[index])
        }
    }

    func applyTemplate(_ newRecipe: FurnitureRecipe) {
        recordUndoAndApply { $0 = newRecipe }
        selectedPartId = newRecipe.parts.first?.id
    }

    func placeOrUpdate(in store: HomeStore) async {
        guard !isSaving else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        let currentRecipe = recipe
        do {
            if let pieceId = activePieceId {
                try await store.applyDocumentResult("Modifier \(currentRecipe.name)") { doc in
                    try FurnitureBaking.update(pieceId: pieceId, recipe: currentRecipe, in: &doc)
                }
            } else {
                let target = FurniturePlacement.targetPosition(
                    snapshot: store.snapshot,
                    selection: store.selection
                )
                let newId = try await store.applyDocumentResult("Ajouter \(currentRecipe.name)") { doc in
                    try FurnitureBaking.place(
                        currentRecipe,
                        in: &doc,
                        x: target.x,
                        y: target.y,
                        level: target.level
                    )
                }
                activePieceId = newId
            }
        } catch {
            errorMessage = FurnitureLocalization.message(for: error, recipe: currentRecipe)
        }
    }
}
#endif
