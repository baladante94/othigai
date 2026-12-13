import SwiftUI
import UniformTypeIdentifiers

enum ScriptText {
    static func load(_ script: Script) -> NSMutableAttributedString {
        if let data = script.rtfd, let text = NSMutableAttributedString(rtfd: data, documentAttributes: nil) { return text }
        return NSMutableAttributedString(string: script.body)
    }

    static func data(_ text: NSAttributedString) -> Data? {
        text.rtfd(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])
    }

    static func style(_ text: NSMutableAttributedString, _ base: [NSAttributedString.Key: Any]) {
        guard let baseFont = base[.font] as? NSFont, let color = base[.foregroundColor] as? NSColor, let basePara = base[.paragraphStyle] as? NSParagraphStyle else { return }
        let all = NSRange(location: 0, length: text.length)
        let usual = usualSize(text)
        var runs: [(NSRange, [NSAttributedString.Key: Any])] = []
        text.enumerateAttributes(in: all) { old, range, _ in
            var new = base
            if let font = old[.font] as? NSFont { new[.font] = matched(font, to: baseFont, usual: usual) }
            if let source = old[.paragraphStyle] as? NSParagraphStyle, let para = source.mutableCopy() as? NSMutableParagraphStyle {
                para.lineSpacing = basePara.lineSpacing
                para.minimumLineHeight = 0
                para.maximumLineHeight = 0
                para.lineHeightMultiple = 0
                let structured = !source.textLists.isEmpty || !source.textBlocks.isEmpty || source.headIndent > 0
                para.alignment = structured ? (source.alignment == .center || source.alignment == .right ? source.alignment : .natural) : basePara.alignment
                for case let block as NSTextTableBlock in para.textBlocks {
                    block.backgroundColor = nil
                    block.setBorderColor(.systemGray)
                    block.table.backgroundColor = nil
                }
                new[.paragraphStyle] = para
            }
            for key in [NSAttributedString.Key.attachment, .underlineStyle, .strikethroughStyle, .link, .baselineOffset, .superscript] {
                if let value = old[key] { new[key] = value }
            }
            if old[.link] != nil { new[.foregroundColor] = NSColor.linkColor } else { new[.foregroundColor] = color }
            runs.append((range, new))
        }
        runs.forEach { text.setAttributes($0.1, range: $0.0) }
    }

    private static func usualSize(_ text: NSAttributedString) -> CGFloat {
        var counts: [CGFloat: Int] = [:]
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let font = value as? NSFont { counts[(font.pointSize * 2).rounded() / 2, default: 0] += range.length }
        }
        return counts.max { $0.value == $1.value ? $0.key > $1.key : $0.value < $1.value }?.key ?? 0
    }

    private static func matched(_ font: NSFont, to base: NSFont, usual: CGFloat) -> NSFont {
        var ratio = usual > 0 ? font.pointSize / usual : 1
        ratio = abs(ratio - 1) < 0.1 ? 1 : min(1.8, max(0.8, ratio))
        let size = (base.pointSize * ratio * 2).rounded() / 2
        let traits = font.fontDescriptor.symbolicTraits
        let weight = base.fontDescriptor.object(forKey: .face) as? String
        var result = traits.contains(.monoSpace)
            ? NSFont.monospacedSystemFont(ofSize: size, weight: traits.contains(.bold) ? .bold : .regular)
            : NSFont.systemFont(ofSize: size, weight: traits.contains(.bold) ? .bold : (weight == "Medium" || base.fontName.hasSuffix("Medium") ? .medium : .regular))
        if traits.contains(.italic) { result = NSFont(descriptor: result.fontDescriptor.withSymbolicTraits(result.fontDescriptor.symbolicTraits.union(.italic)), size: size) ?? result }
        return result
    }

    static func rich(from pasteboard: NSPasteboard) -> NSAttributedString? {
        if let data = pasteboard.data(forType: .rtfd), let text = NSAttributedString(rtfd: data, documentAttributes: nil) { return text }
        if let data = pasteboard.data(forType: .rtf), let text = NSAttributedString(rtf: data, documentAttributes: nil) { return text }
        guard let data = pasteboard.data(forType: .html),
              let source = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else { return nil }
        let offline = source.replacing(#/(?i)<(img|link|iframe|script)\b[^>]*>/#, with: "")
        guard let text = try? NSMutableAttributedString(data: Data(offline.utf8), options: [.documentType: NSAttributedString.DocumentType.html, .characterEncoding: String.Encoding.utf8.rawValue], documentAttributes: nil), text.length > 0 else { return nil }
        if text.string.hasSuffix("\n") && !(pasteboard.string(forType: .string)?.hasSuffix("\n") ?? false) {
            text.deleteCharacters(in: NSRange(location: text.length - 1, length: 1))
        }
        return text
    }

    static func fitImages(_ text: NSAttributedString, width: CGFloat) -> Bool {
        guard width > 20 else { return false }
        var changed = false
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            guard let attachment = value as? NSTextAttachment,
                  let data = attachment.fileWrapper?.regularFileContents,
                  let image = NSImage(data: data), image.size.width > 0 else { return }
            let shown = floor(min(width, chosenWidth(attachment) ?? image.size.width))
            let size = NSSize(width: shown, height: floor(image.size.height * shown / image.size.width))
            if let cell = attachment.attachmentCell as? NSTextAttachmentCell, cell.image?.size == size { return }
            image.size = size
            attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
            changed = true
        }
        return changed
    }

    static func chosenWidth(_ attachment: NSTextAttachment) -> CGFloat? {
        guard let name = attachment.fileWrapper?.preferredFilename, let match = name.firstMatch(of: #/@w([0-9]+)/#), let value = Double(match.1) else { return nil }
        return CGFloat(value)
    }

    static func resized(_ attachment: NSTextAttachment, width: CGFloat?) -> NSTextAttachment? {
        guard let data = attachment.fileWrapper?.regularFileContents else { return nil }
        let wrapper = FileWrapper(regularFileWithContents: data)
        wrapper.preferredFilename = UUID().uuidString + (width.map { "@w\(Int($0))" } ?? "") + ".png"
        return NSTextAttachment(fileWrapper: wrapper)
    }

    static func image(_ png: Data) -> NSAttributedString {
        let wrapper = FileWrapper(regularFileWithContents: png)
        wrapper.preferredFilename = "\(UUID().uuidString).png"
        return NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper))
    }

    static func png(_ image: NSImage) -> Data? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        rep.size = image.size
        return rep.representation(using: .png, properties: [:])
    }

    static func images(from pasteboard: NSPasteboard) -> [NSAttributedString] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier]]
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            return urls.compactMap { NSImage(contentsOf: $0).flatMap(png).map(image) }
        }
        guard pasteboard.string(forType: .string) == nil, pasteboard.availableType(from: [.png, .tiff]) != nil,
              let picture = NSImage(pasteboard: pasteboard), let data = png(picture) else { return [] }
        return [image(data)]
    }

    static func imageBlock(_ images: [NSAttributedString], after text: String) -> NSAttributedString {
        let block = NSMutableAttributedString()
        if !text.isEmpty && !text.hasSuffix("\n") { block.append(NSAttributedString(string: "\n")) }
        for picture in images {
            block.append(picture)
            block.append(NSAttributedString(string: "\n"))
        }
        return block
    }
}

final class RichTextView: NSTextView {
    var pasteboard = NSPasteboard.general
    var baseAttributes: [NSAttributedString.Key: Any] = [:]
    private let gripSize: CGFloat = 22

    private var availableWidth: CGFloat { max(60, bounds.width - textContainerInset.width * 2 - (textContainer?.lineFragmentPadding ?? 0) * 2 - 4) }

    private func images() -> [(index: Int, attachment: NSTextAttachment, frame: NSRect)] {
        guard let storage = textStorage, let manager = layoutManager, let container = textContainer else { return [] }
        var found: [(Int, NSTextAttachment, NSRect)] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let attachment = value as? NSTextAttachment, let size = (attachment.attachmentCell as? NSTextAttachmentCell)?.image?.size else { return }
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let box = manager.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            found.append((range.location, attachment, NSRect(origin: box.origin, size: size)))
        }
        return found
    }

    private func grip(_ frame: NSRect) -> NSRect {
        NSRect(x: frame.maxX - gripSize, y: frame.maxY - gripSize, width: gripSize, height: gripSize)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        for item in images() {
            let box = grip(item.frame).insetBy(dx: 3, dy: 3)
            guard box.intersects(dirtyRect) else { continue }
            NSColor.black.withAlphaComponent(0.65).setFill()
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
            let lines = NSBezierPath()
            for inset in [4.0, 8.0] {
                lines.move(to: NSPoint(x: box.maxX - 3, y: box.minY + inset))
                lines.line(to: NSPoint(x: box.minX + inset, y: box.maxY - 3))
            }
            lines.lineWidth = 1.5
            NSColor.white.setStroke()
            lines.stroke()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if images().contains(where: { grip($0.frame).contains(point) }) {
            NSCursor.crosshair.set()
        } else {
            super.mouseMoved(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        let start = convert(event.locationInWindow, from: nil)
        guard let window, let item = images().first(where: { grip($0.frame).contains(start) }),
              let cell = item.attachment.attachmentCell as? NSTextAttachmentCell, let image = cell.image else {
            super.mouseDown(with: event)
            return
        }
        window.makeFirstResponder(self)
        let original = image.size
        var width = original.width
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            width = min(availableWidth, max(60, original.width + convert(next.locationInWindow, from: nil).x - start.x))
            image.size = NSSize(width: floor(width), height: floor(original.height * floor(width) / original.width))
            item.attachment.attachmentCell = NSTextAttachmentCell(imageCell: image)
            layoutManager?.invalidateLayout(forCharacterRange: NSRange(location: item.index, length: 1), actualCharacterRange: nil)
            needsDisplay = true
        }
        if floor(width) != original.width { setImageWidth(floor(width), at: item.index) }
    }

    func setImageWidth(_ width: CGFloat?, at index: Int) {
        guard let storage = textStorage, index < storage.length,
              let attachment = storage.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment,
              let replacement = ScriptText.resized(attachment, width: width) else { return }
        let range = NSRange(location: index, length: 1)
        let piece = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        piece.addAttribute(.attachment, value: replacement, range: NSRange(location: 0, length: 1))
        _ = ScriptText.fitImages(piece, width: availableWidth)
        guard shouldChangeText(in: range, replacementString: piece.string) else { return }
        storage.replaceCharacters(in: range, with: piece)
        didChangeText()
        needsDisplay = true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        guard let item = images().first(where: { $0.frame.contains(point) }) else { return super.menu(for: event) }
        let menu = NSMenu(title: "Image Size")
        let sizes: [(String, CGFloat?)] = [("Small", 0.25), ("Medium", 0.5), ("Large", 0.75), ("Full Width", 1), ("Original Size", nil)]
        for (title, share) in sizes {
            let entry = menu.addItem(withTitle: title, action: #selector(chooseSize(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = (item.index, share.map { floor(availableWidth * $0) })
        }
        return menu
    }

    @objc private func chooseSize(_ sender: NSMenuItem) {
        guard let (index, width) = sender.representedObject as? (Int, CGFloat?) else { return }
        setImageWidth(width, at: index)
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        super.readablePasteboardTypes + [.png, .tiff]
    }

    override func paste(_ sender: Any?) {
        let images = ScriptText.images(from: pasteboard)
        if !images.isEmpty {
            let block = NSMutableAttributedString(attributedString: ScriptText.imageBlock(images, after: (string as NSString).substring(to: selectedRange().location)))
            block.addAttributes(baseAttributes, range: NSRange(location: 0, length: block.length))
            insert(block)
        } else if let copied = ScriptText.rich(from: pasteboard) {
            let styled = NSMutableAttributedString(attributedString: copied)
            ScriptText.style(styled, baseAttributes)
            insert(styled)
        } else if let plain = pasteboard.string(forType: .string) {
            insert(NSAttributedString(string: plain, attributes: baseAttributes))
        }
    }

    private func insert(_ piece: NSAttributedString) {
        let range = selectedRange()
        guard let storage = textStorage, shouldChangeText(in: range, replacementString: piece.string) else { return }
        storage.replaceCharacters(in: range, with: piece)
        setSelectedRange(NSRange(location: range.location + piece.length, length: 0))
        didChangeText()
        scrollRangeToVisible(selectedRange())
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "v": paste(nil)
        case "c": copy(nil)
        case "x": cut(nil)
        case "a": selectAll(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

final class RichScrollView: NSScrollView {
    let text = RichTextView(usingTextLayoutManager: false)
    var onWidthChange: () -> Void = {}

    override func layout() {
        super.layout()
        onWidthChange()
    }
}

struct RichEditor: NSViewRepresentable {
    let script: Script
    let size: Double
    let onDark: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> RichScrollView {
        let scroll = RichScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let text = scroll.text
        text.isRichText = true
        text.importsGraphics = true
        text.allowsUndo = true
        text.usesFontPanel = false
        text.drawsBackground = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 8, height: 8)
        text.delegate = context.coordinator
        scroll.documentView = text
        context.coordinator.view = scroll
        scroll.onWidthChange = { [weak coordinator = context.coordinator] in coordinator?.fit() }
        return scroll
    }

    func updateNSView(_ view: RichScrollView, context: Context) {
        context.coordinator.update(script, size: size, onDark: onDark)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var view: RichScrollView?
        private var scriptID: UUID?
        private var saved: Data?
        private var body = ""
        private var attributes: [NSAttributedString.Key: Any] = [:]
        private var size = 0.0

        func update(_ script: Script, size newSize: Double, onDark: Bool) {
            guard let text = view?.text, let storage = text.textStorage else { return }
            let resized = newSize != size
            size = newSize
            let color: NSColor = onDark ? .white : .textColor
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = 3
            attributes = [.font: NSFont.systemFont(ofSize: newSize), .foregroundColor: color, .paragraphStyle: paragraph]
            text.insertionPointColor = color
            text.baseAttributes = attributes
            if script.id != scriptID || script.rtfd != saved || script.body != body {
                let end = script.id == scriptID ? min(text.selectedRange().location, storage.length) : 0
                scriptID = script.id
                saved = script.rtfd
                body = script.body
                let loaded = ScriptText.load(script)
                ScriptText.style(loaded, attributes)
                storage.setAttributedString(loaded)
                text.undoManager?.removeAllActions()
                text.setSelectedRange(NSRange(location: min(end, storage.length), length: 0))
                fit()
                if storage.length == 0 { text.typingAttributes = attributes }
            } else if resized {
                restyle()
                text.typingAttributes = attributes
            }
        }

        func fit() {
            guard let view, let storage = view.text.textStorage else { return }
            if ScriptText.fitImages(storage, width: view.contentSize.width - 30) {
                view.text.layoutManager?.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
                view.text.needsDisplay = true
            }
        }

        private func restyle() {
            guard let storage = view?.text.textStorage else { return }
            storage.beginEditing()
            ScriptText.style(storage, attributes)
            storage.endEditing()
        }

        func textDidChange(_ notification: Notification) {
            guard let text = view?.text, let storage = text.textStorage, let id = scriptID else { return }
            if !text.hasMarkedText() {
                restyle()
                if storage.length == 0 { text.typingAttributes = attributes }
                fit()
            }
            saved = ScriptText.data(storage)
            body = storage.string
            Store.shared.update(id, body: body, rtfd: saved)
        }
    }
}

struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            window.trackDrag(from: event) { delta, original in
                window.setFrameOrigin(NSPoint(x: original.minX + delta.x, y: original.minY + delta.y))
            }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}
}
