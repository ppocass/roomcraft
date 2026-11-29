#if os(macOS)
import SwiftUI

/// Actions the focused PLAN window offers to the menu bar. The plan view publishes a fresh value with
/// `.focusedSceneValue(\.planActions, ...)` whenever its state changes; the menus (Shell) read it with
/// `@FocusedValue(\.planActions)`. nil = no plan window focused -> plan menu items disabled.
/// Tool raw values = PlanToolMode raw values: "select", "hand", "wall", "room", "dimension", "text".
struct PlanCommandActions {
    var currentTool: String
    var setTool: @MainActor (String) -> Void
    var selectionCount: Int
    var canPaste: Bool
    var canGroup: Bool          // >= 2 pieces selected, same level, none inside a group
    var canUngroup: Bool        // exactly one furnitureGroup selected
    var canEditRecipe: Bool     // one piece selected that has a Roomcraft recipe
    var canModify: Bool = true  // the selection has an edit sheet (piece, wall, room, label, dimension line)
    var canRotate: Bool = true  // the selection contains pieces that can turn
    var cut: @MainActor () -> Void
    var copy: @MainActor () -> Void
    var paste: @MainActor () -> Void
    var duplicate: @MainActor () -> Void
    var delete: @MainActor () -> Void
    var selectAll: @MainActor () -> Void
    var group: @MainActor () -> Void
    var ungroup: @MainActor () -> Void
    var rotate90: @MainActor () -> Void
    var modify: @MainActor () -> Void            // opens the "Modifier" sheet of the selection
    var editRecipe: @MainActor () -> Void        // opens the furniture editor on the selected piece
    var zoomIn: @MainActor () -> Void
    var zoomOut: @MainActor () -> Void
    var zoomToFit: @MainActor () -> Void
}

/// Actions the focused 3D window offers to the menu bar. Mode raw values = View3DMode raw values:
/// "aerial", "top", "front", "walk".
struct View3DCommandActions {
    var currentMode: String
    var setMode: @MainActor (String) -> Void
    var ceilingsVisible: Bool
    var toggleCeilings: @MainActor () -> Void
    var viewpoints: [(id: String, name: String)]
    var goToViewpoint: @MainActor (String) -> Void
    var saveViewpoint: @MainActor () -> Void     // asks for a name
    var resetView: @MainActor () -> Void
    var zoomIn: @MainActor () -> Void
    var zoomOut: @MainActor () -> Void
}

/// Actions of the focused furniture editor window: Cmd-Z / Maj-Cmd-Z go to the editor history.
struct FurnitureEditorCommandActions {
    var canUndo: Bool
    var canRedo: Bool
    var undo: @MainActor () -> Void
    var redo: @MainActor () -> Void
}

struct FurnitureEditorActionsKey: FocusedValueKey { typealias Value = FurnitureEditorCommandActions }

struct PlanActionsKey: FocusedValueKey { typealias Value = PlanCommandActions }
struct View3DActionsKey: FocusedValueKey { typealias Value = View3DCommandActions }

extension FocusedValues {
    var planActions: PlanCommandActions? {
        get { self[PlanActionsKey.self] }
        set { self[PlanActionsKey.self] = newValue }
    }
    var furnitureEditorActions: FurnitureEditorCommandActions? {
        get { self[FurnitureEditorActionsKey.self] }
        set { self[FurnitureEditorActionsKey.self] = newValue }
    }
    var view3DActions: View3DCommandActions? {
        get { self[View3DActionsKey.self] }
        set { self[View3DActionsKey.self] = newValue }
    }
}
#endif
