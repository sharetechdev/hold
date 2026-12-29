import AppKit

/// Shared drop behaviour for the menu bar symbol and the open shelf.
/// Items being dragged out of Hold's own list are ignored.
final class DropTarget {
    var onDrop: ((NSDraggingInfo) -> Bool)?
    var onHighlight: ((Bool) -> Void)?
    func operation(_ s: NSDraggingInfo) -> NSDragOperation {
        if s.draggingSource is ShelfTable || s.draggingSource is DragAllView { return [] }
        return dropOperation(allowed: s.draggingSourceOperationMask)
    }
    func entered(_ s: NSDraggingInfo) -> NSDragOperation {
        let op = operation(s)
        if op != [] { onHighlight?(true) }
        return op
    }
    func ended() { onHighlight?(false) }
    func perform(_ s: NSDraggingInfo) -> Bool {
        ended()
        return operation(s) == [] ? false : onDrop?(s) ?? false
    }
}

class DropView: NSView {
    let target = DropTarget()
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { target.entered(s) }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { target.operation(s) }
    override func draggingExited(_ s: NSDraggingInfo?) { target.ended() }
    override func draggingEnded(_ s: NSDraggingInfo) { target.ended() }
    override func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool { target.perform(s) }
}

/// Sits over the menu bar symbol.
final class SymbolView: DropView {
    var onClick: (() -> Void)?
    var hot = false { didSet { needsDisplay = true } }
    override func draw(_ r: NSRect) {
        guard hot else { return }
        NSColor.controlAccentColor.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
}

/// The window takes drops too, so the title bar works as well as the content.
final class ShelfPanel: NSPanel, NSDraggingDestination {
    var target: DropTarget?
    func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { target?.entered(s) ?? [] }
    func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { target?.operation(s) ?? [] }
    func draggingExited(_ s: NSDraggingInfo?) { target?.ended() }
    func draggingEnded(_ s: NSDraggingInfo) { target?.ended() }
    func prepareForDragOperation(_ s: NSDraggingInfo) -> Bool { true }
    func performDragOperation(_ s: NSDraggingInfo) -> Bool { target?.perform(s) ?? false }
}

final class ShelfTable: NSTableView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
