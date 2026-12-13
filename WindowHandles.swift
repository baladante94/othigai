import SwiftUI

extension NSWindow {
    func trackDrag(from event: NSEvent, _ change: (NSPoint, NSRect) -> Void) {
        let start = convertPoint(toScreen: event.locationInWindow)
        let original = frame
        while let next = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            let now = convertPoint(toScreen: next.locationInWindow)
            change(NSPoint(x: now.x - start.x, y: now.y - start.y), original)
        }
    }
}

struct ClickThroughHotspot: NSViewRepresentable {
    final class Marker: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    static weak var current: Marker?

    static var screenFrame: NSRect? {
        guard let view = current, let window = view.window else { return nil }
        return window.convertToScreen(view.convert(view.bounds, to: nil))
    }

    func makeNSView(context: Context) -> Marker {
        let view = Marker()
        ClickThroughHotspot.current = view
        return view
    }

    func updateNSView(_ view: Marker, context: Context) {}
}

final class ResizeOverlay: NSView {
    private struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1)
        static let right = Edges(rawValue: 2)
        static let top = Edges(rawValue: 4)
        static let bottom = Edges(rawValue: 8)
    }

    private let margin: CGFloat = 6
    private let grip: CGFloat = 18

    private func edges(at point: NSPoint) -> Edges {
        guard bounds.contains(point) else { return [] }
        if point.x >= bounds.maxX - grip && point.y <= grip { return [.right, .bottom] }
        var found: Edges = []
        if point.x <= margin { found.insert(.left) }
        if point.x >= bounds.maxX - margin { found.insert(.right) }
        if point.y <= margin { found.insert(.bottom) }
        if point.y >= bounds.maxY - margin { found.insert(.top) }
        return found
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        edges(at: convert(point, from: superview)).isEmpty ? nil : self
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        let w = bounds.width, h = bounds.height
        addCursorRect(NSRect(x: 0, y: margin, width: margin, height: h - margin * 2), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: w - margin, y: grip, width: margin, height: h - grip - margin), cursor: .resizeLeftRight)
        addCursorRect(NSRect(x: margin, y: 0, width: w - grip - margin, height: margin), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: margin, y: h - margin, width: w - margin * 2, height: margin), cursor: .resizeUpDown)
        addCursorRect(NSRect(x: w - grip, y: 0, width: grip, height: grip), cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        let held = edges(at: convert(event.locationInWindow, from: nil))
        window.trackDrag(from: event) { delta, original in
            var frame = original
            let minimum = window.minSize
            if held.contains(.right) { frame.size.width = max(minimum.width, original.width + delta.x) }
            if held.contains(.left) {
                frame.size.width = max(minimum.width, original.width - delta.x)
                frame.origin.x = original.maxX - frame.width
            }
            if held.contains(.top) { frame.size.height = max(minimum.height, original.height + delta.y) }
            if held.contains(.bottom) {
                frame.size.height = max(minimum.height, original.height - delta.y)
                frame.origin.y = original.maxY - frame.height
            }
            window.setFrame(frame, display: true)
        }
    }
}
