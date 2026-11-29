#if os(macOS)
import Foundation
import SwiftUI
import RoomcraftCore

/// Text field of the furniture editor whose keystrokes are folded into one undo step.
enum FurnitureTextField: Hashable {
    case recipeName
    case partName
    case partField(String)
}

extension FurnitureRecipe {
    /// Applies a change to the selected part, wherever it is; does nothing when no part is selected.
    mutating func mutateSelectedPart(_ selectedPartId: String?, _ mutate: (inout FurniturePart) -> Void) {
        guard let selectedPartId,
              let index = parts.firstIndex(where: { $0.id == selectedPartId }) else { return }
        mutate(&parts[index])
    }
}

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
    /// Goes up on every undo/redo: the inspector fields resync on it even when one of them has the focus.
    @Published private(set) var historyRevision = 0

    private let maxHistory = 100
    /// Recipe as it was when the continuous gesture (slider drag, color picker) started, if one is open.
    private var gestureStartRecipe: FurnitureRecipe?
    /// Text field being edited right now; its keystrokes are folded into one undo step.
    private var editingTextField: FurnitureTextField?
    private var textFieldStartRecipe: FurnitureRecipe?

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
        endTextEditing()
        gestureStartRecipe = nil
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(recipe)
        if redoStack.count > maxHistory {
            redoStack.removeFirst(redoStack.count - maxHistory)
        }
        recipe = previous
        reconcileSelection()
        errorMessage = nil
        historyRevision += 1
    }

    func redo() {
        endTextEditing()
        gestureStartRecipe = nil
        guard let next = redoStack.popLast() else { return }
        undoStack.append(recipe)
        if undoStack.count > maxHistory {
            undoStack.removeFirst(undoStack.count - maxHistory)
        }
        recipe = next
        reconcileSelection()
        errorMessage = nil
        historyRevision += 1
    }

    private func recordUndoAndApply(_ transform: (inout FurnitureRecipe) -> Void) {
        pushUndo(recipe)
        apply(transform)
    }

    private func pushUndo(_ snapshot: FurnitureRecipe) {
        undoStack.append(snapshot)
        if undoStack.count > maxHistory {
            undoStack.removeFirst(undoStack.count - maxHistory)
        }
        redoStack.removeAll()
    }

    private func apply(_ transform: (inout FurnitureRecipe) -> Void) {
        var next = recipe
        transform(&next)
        guard next != recipe else { return }
        recipe = next
        errorMessage = nil
    }

    // MARK: - One undo step per gesture

    /// Slider or color picker: every value of the drag updates the preview, one undo step for the whole gesture.
    func beginContinuousEdit() {
        endTextEditing()
        if gestureStartRecipe == nil {
            gestureStartRecipe = recipe
        }
    }

    func endContinuousEdit() {
        guard let start = gestureStartRecipe else { return }
        gestureStartRecipe = nil
        guard start != recipe else { return }
        pushUndo(start)
    }

    /// Undoable edit that is not part of a gesture (button click, menu choice).
    func performUndoableEdit(_ transform: (inout FurnitureRecipe) -> Void) {
        endContinuousEdit()
        endTextEditing()
        recordUndoAndApply(transform)
    }

    /// First keystroke of a text field: remembers the recipe before the field was edited.
    func beginTextEditing(_ field: FurnitureTextField) {
        endContinuousEdit()
        if editingTextField == field, textFieldStartRecipe != nil { return }
        endTextEditing()
        editingTextField = field
        textFieldStartRecipe = recipe
    }

    /// Keystrokes inside a text field edit `recipe` without pushing a step each time.
    func updateWhileTextEditing(_ transform: (inout FurnitureRecipe) -> Void) {
        apply(transform)
    }

    /// Keystrokes of the "Nom" field of the inspector (one undo step per edit, see beginTextEditing).
    func setPartNameLive(_ name: String) {
        updateWhileTextEditing { draft in
            mutateSelectedPart(&draft) { $0.name = name }
        }
    }

    /// End of a text field edit (Return, focus loss, another edit, undo): the whole edit is one undo step.
    func endTextEditing() {
        guard let start = textFieldStartRecipe else { return }
        let field = editingTextField
        editingTextField = nil
        textFieldStartRecipe = nil
        guard start != recipe else { return }
        pushUndo(start)
        // A slash typed in the name field must not rebuild the other fields while they hold the focus.
        if field != .recipeName {
            historyRevision += 1
        }
    }

    /// The edited piece is gone from the document (deleted or its creation undone): the button places a new one.
    func detachFromDocument(message: String?) {
        guard activePieceId != nil else { return }
        activePieceId = nil
        if let message {
            errorMessage = message
        }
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

    /// Keystrokes of the "Nom du meuble" field (one undo step per edit, see beginTextEditing).
    func setRecipeName(_ name: String) {
        updateWhileTextEditing { $0.name = name }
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
        performUndoableEdit { $0.parts.append(part) }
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
        performUndoableEdit { $0.parts.append(part) }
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
        performUndoableEdit { $0.parts.insert(copy, at: index + 1) }
        self.selectedPartId = newId
    }

    func deleteSelected() {
        guard let selectedPartId,
              let index = recipe.parts.firstIndex(where: { $0.id == selectedPartId }) else { return }
        performUndoableEdit { $0.parts.remove(at: index) }
        if recipe.parts.isEmpty {
            self.selectedPartId = nil
        } else {
            let nextIndex = min(index, recipe.parts.count - 1)
            self.selectedPartId = recipe.parts[nextIndex].id
        }
    }

    func updateSelectedPart(_ mutate: (inout FurniturePart) -> Void) {
        performUndoableEdit { draft in
            mutateSelectedPart(&draft, mutate)
        }
    }

    /// Preview update during a slider drag or a text field edit: no undo step until the gesture ends.
    func updateSelectedPartLive(_ mutate: (inout FurniturePart) -> Void) {
        apply { draft in
            mutateSelectedPart(&draft, mutate)
        }
    }

    private func mutateSelectedPart(_ draft: inout FurnitureRecipe, _ mutate: (inout FurniturePart) -> Void) {
        guard let selectedPartId,
              let index = draft.parts.firstIndex(where: { $0.id == selectedPartId }) else { return }
        mutate(&draft.parts[index])
    }

    func applyTemplate(_ newRecipe: FurnitureRecipe) {
        performUndoableEdit { $0 = newRecipe }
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
