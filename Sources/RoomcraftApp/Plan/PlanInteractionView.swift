#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

struct PlanInteractionCallbacks {
    var isHandMode: Bool
    var onPan: (CGSize) -> Void
    var onZoom: (Double, CGPoint) -> Void
    var onSmartMagnify: (CGPoint) -> Void
    var onRotateBegan: () -> Void
    var onRotateChanged: (Double, Bool, CGPoint) -> Void
    var onRotateEnded: (Bool) -> Void
    var onMouseDown: (CGPoint, Int, Bool, Bool) -> Void
    var onMouseDragged: (CGPoint, Bool, Bool, Bool) -> Void
    var onMouseUp: (CGPoint) -> Void
    var onMouseMoved: (CGPoint, Bool) -> Void
    var onMouseExited: () -> Void
    var onFlagsChanged: (Bool, Bool, Bool) -> Void
    var onMoveByStep: (Double, Double) -> Bool
    var onEscape: () -> Void
    var onEnterKey: () -> Bool
    var onSetToolMode: (PlanToolMode) -> Void
    var onCopy: () -> Bool
    var onCut: () -> Bool
    var onPaste: () -> Bool
    var onDelete: () -> Bool
    var onDuplicate: () -> Bool
    var onGroup: () -> Bool
    var onUngroup: () -> Bool
    var onZoomIn: () -> Void
    var onZoomOut: () -> Void
    var onZoomToFit: () -> Void
    var onSelectAll: () -> Void
    var canCopy: () -> Bool
    var canPaste: () -> Bool
    var cursorForPoint: (CGPoint, Bool, Bool) -> NSCursor
    var buildContextMenu: (CGPoint) -> NSMenu?
    /// A catalog piece is dragged over the plan (id, point) or left it (nil, point).
    var onCatalogDrag: (String?, CGPoint) -> Void = { _, _ in }
    /// A catalog piece is dropped on the plan: returns true when it was accepted.
    var onCatalogDrop: (String, CGPoint) -> Bool = { _, _ in false }
}

struct PlanInteractionView: NSViewRepresentable {
    var callbacks: PlanInteractionCallbacks

    func makeNSView(context: Context) -> PlanInteractionNSView {
        let view = PlanInteractionNSView()
        view.callbacks = callbacks
        return view
    }

    func updateNSView(_ nsView: PlanInteractionNSView, context: Context) {
        nsView.callbacks = callbacks
        nsView.refreshCursorAtCurrentMouse()
    }
    static func dismantleNSView(_ nsView: PlanInteractionNSView, coordinator: ()) {
        nsView.cleanupObservers()
    }
}

final class PlanInteractionNSView: NSView, NSMenuItemValidation, NSUserInterfaceValidations {
    var callbacks: PlanInteractionCallbacks?

    private var trackingArea: NSTrackingArea?
    private var isSpaceHeld = false
    private var isPanDragging = false
    private var isMiddlePanDragging = false
    private var lastPanScreenPoint: CGPoint = .zero
    private var windowObserverTokens: [NSObjectProtocol] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func cleanupObservers() {
        for token in windowObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
        windowObserverTokens.removeAll()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        cleanupObservers()
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        cleanupObservers()
        registerForDraggedTypes([.string])

        guard let window else { return }
        windowObserverTokens.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.isSpaceHeld = false
                    self?.isPanDragging = false
                    self?.isMiddlePanDragging = false
                }
            }
        )

        Task { @MainActor [weak self] in
            guard let self, let win = self.window else { return }
            if win.firstResponder == nil || win.firstResponder === win {
                win.makeFirstResponder(self)
            }
        }
    }

    override func resignFirstResponder() -> Bool {
        isSpaceHeld = false
        return super.resignFirstResponder()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeInKeyWindow, .inVisibleRect, .mouseMoved, .mouseEnteredAndExited, .cursorUpdate],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        applyCursor(at: loc)
    }

    func refreshCursorAtCurrentMouse() {
        guard let window else { return }
        let windowLoc = window.mouseLocationOutsideOfEventStream
        let loc = convert(windowLoc, from: nil)
        if bounds.contains(loc) {
            applyCursor(at: loc)
        }
    }

    private func applyCursor(at loc: CGPoint) {
        if isPanDragging || isMiddlePanDragging {
            NSCursor.closedHand.set()
            return
        }
        if isSpaceHeld || callbacks?.isHandMode == true {
            NSCursor.openHand.set()
            return
        }
        if let cursor = callbacks?.cursorForPoint(loc, isSpaceHeld, false) {
            cursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

    // MARK: - Drop of a catalog piece (drag from the furniture panel)

    private func catalogPieceId(_ sender: NSDraggingInfo) -> String? {
        sender.draggingPasteboard.string(forType: .string).flatMap(CatalogDrag.pieceId(from:))
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingUpdated(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let id = catalogPieceId(sender) else { return [] }
        callbacks?.onCatalogDrag(id, convert(sender.draggingLocation, from: nil))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        callbacks?.onCatalogDrag(nil, .zero)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        catalogPieceId(sender) != nil
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let id = catalogPieceId(sender) else { return false }
        let point = convert(sender.draggingLocation, from: nil)
        callbacks?.onCatalogDrag(nil, point)
        window?.makeFirstResponder(self)
        return callbacks?.onCatalogDrop(id, point) ?? false
    }

    // MARK: - Trackpad & Mouse Wheel Gestures

    override func scrollWheel(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let cmd = event.modifierFlags.contains(.command)
        let sens = max(0.1, AppPreferences.shared.zoomSensitivity)

        if event.hasPreciseScrollingDeltas {
            let shouldZoom = (AppPreferences.shared.trackpadTwoFinger2D == "zoom") != cmd
            if shouldZoom {
                let rawDelta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
                    ? event.scrollingDeltaY
                    : event.scrollingDeltaX
                let factor = min(2.0, max(0.5, exp(rawDelta * 0.01 * sens)))
                callbacks?.onZoom(factor, loc)
            } else {
                callbacks?.onPan(CGSize(width: event.scrollingDeltaX, height: event.scrollingDeltaY))
            }
            return
        }

        let shouldZoom = AppPreferences.shared.mouseWheelZooms ? !cmd : cmd
        if shouldZoom {
            let rawDelta = abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX)
                ? event.scrollingDeltaY
                : event.scrollingDeltaX
            let factor = exp(rawDelta * 0.08 * sens)
            callbacks?.onZoom(factor, loc)
        } else {
            var dx = event.scrollingDeltaX * 8.0
            var dy = event.scrollingDeltaY * 8.0
            if event.modifierFlags.contains(.shift), abs(dx) < 1e-6, abs(dy) > 1e-6 {
                dx = dy
                dy = 0
            }
            callbacks?.onPan(CGSize(width: dx, height: dy))
        }
    }

    override func magnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let sens = max(0.1, AppPreferences.shared.zoomSensitivity)
        let factor = max(0.1, 1.0 + event.magnification * sens)
        callbacks?.onZoom(factor, loc)
    }

    override func smartMagnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        callbacks?.onSmartMagnify(loc)
    }

    override func rotate(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let cmd = event.modifierFlags.contains(.command)
        switch event.phase {
        case .began:
            callbacks?.onRotateBegan()
            if abs(event.rotation) > 1e-6 {
                callbacks?.onRotateChanged(Double(event.rotation), cmd, loc)
            }
        case .changed:
            callbacks?.onRotateChanged(Double(event.rotation), cmd, loc)
        case .ended:
            callbacks?.onRotateEnded(false)
        case .cancelled:
            callbacks?.onRotateEnded(true)
        default:
            if event.phase == [] {
                callbacks?.onRotateChanged(Double(event.rotation), cmd, loc)
            }
        }
    }

    // MARK: - Mouse Events

    override func mouseMoved(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let cmd = event.modifierFlags.contains(.command)
        callbacks?.onMouseMoved(loc, cmd)
        applyCursor(at: loc)
    }

    override func mouseExited(with event: NSEvent) {
        callbacks?.onMouseExited()
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.modifierFlags.contains(.control) && !isSpaceHeld {
            super.mouseDown(with: event)
            return
        }
        let loc = convert(event.locationInWindow, from: nil)
        if isSpaceHeld || callbacks?.isHandMode == true {
            isPanDragging = true
            lastPanScreenPoint = loc
            NSCursor.closedHand.set()
            return
        }
        let shift = event.modifierFlags.contains(.shift)
        let cmd = event.modifierFlags.contains(.command)
        callbacks?.onMouseDown(loc, event.clickCount, shift, cmd)
        applyCursor(at: loc)
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if isPanDragging {
            let delta = CGSize(width: loc.x - lastPanScreenPoint.x, height: loc.y - lastPanScreenPoint.y)
            lastPanScreenPoint = loc
            callbacks?.onPan(delta)
            NSCursor.closedHand.set()
            return
        }
        let shift = event.modifierFlags.contains(.shift)
        let option = event.modifierFlags.contains(.option)
        let cmd = event.modifierFlags.contains(.command)
        callbacks?.onMouseDragged(loc, shift, option, cmd)
        if let cursor = callbacks?.cursorForPoint(loc, isSpaceHeld, true) {
            cursor.set()
        }
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        if isPanDragging {
            isPanDragging = false
            applyCursor(at: loc)
            return
        }
        callbacks?.onMouseUp(loc)
        applyCursor(at: loc)
    }

    override func otherMouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let loc = convert(event.locationInWindow, from: nil)
        isMiddlePanDragging = true
        lastPanScreenPoint = loc
        NSCursor.closedHand.set()
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard isMiddlePanDragging else { return }
        let loc = convert(event.locationInWindow, from: nil)
        let delta = CGSize(width: loc.x - lastPanScreenPoint.x, height: loc.y - lastPanScreenPoint.y)
        lastPanScreenPoint = loc
        callbacks?.onPan(delta)
        NSCursor.closedHand.set()
    }

    override func otherMouseUp(with event: NSEvent) {
        guard isMiddlePanDragging else { return }
        isMiddlePanDragging = false
        let loc = convert(event.locationInWindow, from: nil)
        applyCursor(at: loc)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        window?.makeFirstResponder(self)
        let loc = convert(event.locationInWindow, from: nil)
        return callbacks?.buildContextMenu(loc)
    }

    // MARK: - Keyboard & Modifiers

    override func flagsChanged(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        let option = event.modifierFlags.contains(.option)
        let cmd = event.modifierFlags.contains(.command)
        callbacks?.onFlagsChanged(shift, option, cmd)
        super.flagsChanged(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !(window?.firstResponder is NSText) {
            let mods = event.modifierFlags.intersection([.command, .control, .option, .shift])
            let ch = event.charactersIgnoringModifiers?.lowercased()
            let chars = event.characters?.lowercased()

            if mods == .command, ch == "d" {
                if callbacks?.onDuplicate() == true { return true }
            }
            if mods == .command, ch == "g" {
                if callbacks?.onGroup() == true { return true }
            }
            if mods == [.command, .shift], ch == "g" {
                if callbacks?.onUngroup() == true { return true }
            }
            if mods.contains(.command), !mods.contains(.control), !mods.contains(.option) {
                if ch == "+" || ch == "=" || chars == "+" || event.keyCode == 69 {
                    callbacks?.onZoomIn()
                    return true
                }
                if ch == "-" || chars == "-" || event.keyCode == 78 {
                    callbacks?.onZoomOut()
                    return true
                }
                if ch == "0" || chars == "0" || event.keyCode == 29 || event.keyCode == 82 {
                    callbacks?.onZoomToFit()
                    return true
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if window?.firstResponder is NSText {
            super.keyDown(with: event)
            return
        }
        let mods = event.modifierFlags.intersection([.command, .control, .option])

        if mods.isEmpty {
            switch event.keyCode {
            case 49: // Space
                if !event.isARepeat {
                    isSpaceHeld = true
                    refreshCursorAtCurrentMouse()
                }
                return
            case 53: // Escape
                callbacks?.onEscape()
                return
            case 36, 76: // Return / Enter
                if callbacks?.onEnterKey() == true {
                    return
                }
            case 51, 117: // Backspace / Forward Delete
                if callbacks?.onDelete() == true {
                    return
                }
            case 123: // Left
                if callbacks?.onMoveByStep(-(event.modifierFlags.contains(.shift) ? 10.0 : 1.0), 0) == true { return }
            case 124: // Right
                if callbacks?.onMoveByStep(event.modifierFlags.contains(.shift) ? 10.0 : 1.0, 0) == true { return }
            case 125: // Down
                if callbacks?.onMoveByStep(0, event.modifierFlags.contains(.shift) ? 10.0 : 1.0) == true { return }
            case 126: // Up
                if callbacks?.onMoveByStep(0, -(event.modifierFlags.contains(.shift) ? 10.0 : 1.0)) == true { return }
            default:
                if !event.modifierFlags.contains(.shift),
                   let ch = event.charactersIgnoringModifiers?.lowercased() {
                    switch ch {
                    case "v": callbacks?.onSetToolMode(.select); return
                    case "h": callbacks?.onSetToolMode(.hand); return
                    case "w": callbacks?.onSetToolMode(.wall); return
                    case "r": callbacks?.onSetToolMode(.room); return
                    case "d": callbacks?.onSetToolMode(.dimension); return
                    case "t": callbacks?.onSetToolMode(.text); return
                    default: break
                    }
                }
            }
        }

        super.keyDown(with: event)
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 {
            isSpaceHeld = false
            refreshCursorAtCurrentMouse()
            return
        }
        super.keyUp(with: event)
    }

    // MARK: - Responder Chain Edit Actions

    @objc func copy(_ sender: Any?) {
        _ = callbacks?.onCopy()
    }

    @objc func cut(_ sender: Any?) {
        _ = callbacks?.onCut()
    }

    @objc func paste(_ sender: Any?) {
        _ = callbacks?.onPaste()
    }

    @objc func delete(_ sender: Any?) {
        _ = callbacks?.onDelete()
    }

    override func selectAll(_ sender: Any?) {
        callbacks?.onSelectAll()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        validateAction(menuItem.action)
    }

    func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        validateAction(item.action)
    }

    private func validateAction(_ action: Selector?) -> Bool {
        switch action {
        case #selector(copy(_:)), #selector(cut(_:)), #selector(delete(_:)):
            return callbacks?.canCopy() ?? false
        case #selector(paste(_:)):
            return callbacks?.canPaste() ?? false
        case #selector(selectAll(_:)):
            return true
        default:
            return true
        }
    }
}
#endif
