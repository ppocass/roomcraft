#if os(macOS)
import AppKit
import SwiftUI
import RoomcraftCore

struct PlanInteractionCallbacks {
    var onPan: (CGSize) -> Void
    var onZoom: (Double, CGPoint) -> Void
    var onMouseDown: (CGPoint, Bool) -> Void
    var onMouseDragged: (CGPoint, Bool) -> Void
    var onMouseUp: (CGPoint) -> Void
    var onMoveByStep: (Double, Double) -> Bool
    var onRotateSelection: () -> Bool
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
    }
}

final class PlanInteractionNSView: NSView {
    var callbacks: PlanInteractionCallbacks?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let dx = event.hasPreciseScrollingDeltas ? event.scrollingDeltaX : event.scrollingDeltaX * 8.0
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 8.0

        if event.modifierFlags.contains(.command) {
            let factor = exp(dy * 0.01)
            callbacks?.onZoom(factor, loc)
        } else {
            callbacks?.onPan(CGSize(width: dx, height: dy))
        }
    }

    override func magnify(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let factor = max(0.1, 1.0 + event.magnification)
        callbacks?.onZoom(factor, loc)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let loc = convert(event.locationInWindow, from: nil)
        let shift = event.modifierFlags.contains(.shift)
        callbacks?.onMouseDown(loc, shift)
    }

    override func mouseDragged(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        let option = event.modifierFlags.contains(.option)
        callbacks?.onMouseDragged(loc, option)
    }

    override func mouseUp(with event: NSEvent) {
        let loc = convert(event.locationInWindow, from: nil)
        callbacks?.onMouseUp(loc)
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option])
        guard modifiers.isEmpty else {
            super.keyDown(with: event)
            return
        }

        let step = event.modifierFlags.contains(.shift) ? 10.0 : 1.0
        switch event.keyCode {
        case 123: // Left
            if callbacks?.onMoveByStep(-step, 0) == true { return }
        case 124: // Right
            if callbacks?.onMoveByStep(step, 0) == true { return }
        case 125: // Down (plan y increases downward)
            if callbacks?.onMoveByStep(0, step) == true { return }
        case 126: // Up (plan y decreases upward)
            if callbacks?.onMoveByStep(0, -step) == true { return }
        default:
            if event.charactersIgnoringModifiers?.lowercased() == "r" {
                if callbacks?.onRotateSelection() == true { return }
            }
        }
        super.keyDown(with: event)
    }
}
#endif
