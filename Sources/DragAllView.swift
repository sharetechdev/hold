import AppKit

/// The bar above the list. Dragging it drags everything on the shelf at once.
final class DragAllView: NSView, NSDraggingSource {
    var items: () -> [Item] = { [] }
    var count = 0 { didSet { label.stringValue = "Drag all \(count) items"; isHidden = count < 2 } }
    private let label = NSTextField(labelWithString: "")
    private var dragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        let icon = NSImageView(image: NSImage(systemSymbolName: "square.stack.3d.up.fill", accessibilityDescription: nil) ?? NSImage())
        let row = NSStackView(views: [icon, label])
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor), row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: 30)])
        toolTip = "Drag this bar to drop everything at once"
        isHidden = true
    }
    required init?(coder: NSCoder) { nil }

    override func draw(_ r: NSRect) {
        NSColor.controlAccentColor.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
    }
    // The bar handles the mouse itself, so its icon and label can be grabbed too.
    override func hitTest(_ p: NSPoint) -> NSView? { super.hitTest(p) == nil ? nil : self }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { dragging = false }
    override func mouseDragged(with event: NSEvent) {
        guard !dragging else { return }
        let held = items()
        guard !held.isEmpty else { return }
        dragging = true
        let p = convert(event.locationInWindow, from: nil)
        let dragged = held.enumerated().map { i, item -> NSDraggingItem in
            let d = NSDraggingItem(pasteboardWriter: item.writer)
            let step = CGFloat(min(i, 4)) * 4
            d.setDraggingFrame(NSRect(x: p.x - 16 + step, y: p.y - 16 - step, width: 32, height: 32),
                               contents: item.icon)
            return d
        }
        beginDraggingSession(with: dragged, event: event, source: self)
    }
    func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation {
        c == .outsideApplication ? .copy : []
    }
}
