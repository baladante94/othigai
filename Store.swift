import AppKit
import Combine

struct Script: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var body: String
    var rtfd: Data?
}

final class Store: ObservableObject {
    static let shared = Store()

    @Published var scripts: [Script] { didSet { scheduleSave() } }
    @Published var selection: UUID? {
        didSet {
            defaults.set(selection?.uuidString, forKey: "selection")
            if oldValue != selection { restart() }
        }
    }
    @Published var playing = false
    @Published var speed: Double { didSet { defaults.set(speed, forKey: "speed") } }
    @Published var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    @Published var opacity: Double { didSet { defaults.set(opacity, forKey: "opacity") } }
    @Published var hideFromCapture: Bool { didSet { defaults.set(hideFromCapture, forKey: "hideFromCapture") } }
    @Published var noteFontSize: Double { didSet { defaults.set(noteFontSize, forKey: "noteFontSize") } }
    @Published var noteMode: Bool {
        didSet {
            defaults.set(noteMode, forKey: "noteMode")
            if noteMode { playing = false }
        }
    }
    @Published var voiceActivated: Bool { didSet { defaults.set(voiceActivated, forKey: "voiceActivated") } }
    @Published var clickThrough = false

    let restartRequest = PassthroughSubject<Void, Never>()
    let jumpRequest = PassthroughSubject<Double, Never>()

    private let defaults = UserDefaults.standard
    private let file: URL
    private var pendingSave: DispatchWorkItem?

    var current: Script? { scripts.first { $0.id == selection } }

    private init() {
        let dir = ProcessInfo.processInfo.environment["OTHIGAI_DATA_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Othigai")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        file = dir.appendingPathComponent("scripts.json")
        if ProcessInfo.processInfo.environment["OTHIGAI_DATA_DIR"] == nil && !FileManager.default.fileExists(atPath: file.path) {
            let old = dir.deletingLastPathComponent().appendingPathComponent("Kurippu/scripts.json")
            try? FileManager.default.copyItem(at: old, to: file)
            for (key, value) in UserDefaults.standard.persistentDomain(forName: "com.bala.kurippu") ?? [:] where !key.hasPrefix("NS") {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
        defaults.register(defaults: ["speed": 30.0, "fontSize": 24.0, "opacity": 0.85, "hideFromCapture": true, "noteFontSize": 16.0])
        noteFontSize = defaults.double(forKey: "noteFontSize")
        voiceActivated = defaults.bool(forKey: "voiceActivated")
        noteMode = defaults.bool(forKey: "noteMode")
        speed = defaults.double(forKey: "speed")
        fontSize = defaults.double(forKey: "fontSize")
        opacity = defaults.double(forKey: "opacity")
        hideFromCapture = defaults.bool(forKey: "hideFromCapture")

        let saved: [Script]?
        if let data = try? Data(contentsOf: file) {
            saved = try? JSONDecoder().decode([Script].self, from: data)
            if saved == nil { try? FileManager.default.copyItem(at: file, to: dir.appendingPathComponent("scripts-unreadable-\(Int(Date().timeIntervalSince1970)).json")) }
        } else {
            saved = nil
        }
        let loaded = saved ?? [Script(title: "Welcome", body: Store.welcome)]
        scripts = loaded
        let last = defaults.string(forKey: "selection").flatMap(UUID.init)
        selection = loaded.contains { $0.id == last } ? last : loaded.first?.id
    }

    func addScript() {
        let script = Script(title: "Untitled", body: "")
        scripts.append(script)
        selection = script.id
    }

    func delete(_ id: UUID) {
        scripts.removeAll { $0.id == id }
        if selection == id { selection = scripts.first?.id }
    }

    func restart() {
        playing = false
        restartRequest.send()
    }

    func changeSpeed(_ delta: Double) { speed = min(150, max(5, speed + delta)) }
    func changeFont(_ delta: Double) {
        if noteMode { noteFontSize = min(40, max(12, noteFontSize + delta)) }
        else { fontSize = min(64, max(14, fontSize + delta)) }
    }

    func update(_ id: UUID, body: String, rtfd: Data?) {
        guard let i = scripts.firstIndex(where: { $0.id == id }) else { return }
        var script = scripts[i]
        script.body = body
        script.rtfd = rtfd
        scripts[i] = script
    }

    @discardableResult
    func appendClipboard(_ pasteboard: NSPasteboard = .general) -> Bool {
        guard let script = current else { return false }
        let text = ScriptText.load(script)
        let images = ScriptText.images(from: pasteboard)
        if !images.isEmpty {
            text.append(ScriptText.imageBlock(images, after: text.string))
        } else if let added = ScriptText.rich(from: pasteboard) ?? pasteboard.string(forType: .string).map(NSAttributedString.init(string:)), added.length > 0 {
            let base: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.textColor, .paragraphStyle: NSParagraphStyle.default]
            ScriptText.style(text, base)
            let piece = NSMutableAttributedString(attributedString: added)
            ScriptText.style(piece, base)
            if !text.string.isEmpty && !text.string.hasSuffix("\n") { text.append(NSAttributedString(string: "\n", attributes: base)) }
            text.append(piece)
        } else {
            return false
        }
        update(script.id, body: text.string, rtfd: ScriptText.data(text))
        return true
    }

    private func scheduleSave() {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    func save() {
        pendingSave?.cancel()
        if let data = try? JSONEncoder().encode(scripts) { try? data.write(to: file, options: .atomic) }
    }

    static let welcome = """
    Welcome to Othigai.

    Keep this window just below your camera, so you look at the people while you read.

    Press Control + Option + Space to start or pause. These shortcuts work even while Zoom, Meet or Teams is in front.

    Control + Option + Up or Down changes the speed.

    Control + Option + Left or Right jumps back or forward.

    Control + Option + R starts again from the top.

    Control + Option + H hides or shows this window.

    Control + Option + T, or the pointer icon next to the Note switch, lets your clicks pass through to the app behind. Press it again to turn that off.

    Paste a screenshot into a note with Command + V, or press Control + Option + V from any app to add what you copied to the end.

    To resize a picture in Note mode, drag its bottom right corner, or right click it and pick a size.

    Drag the top bar to move this window, drag an edge to resize it, and use the slider to change how see-through it is.

    Control + Option + N switches between the scrolling prompter and a still note you can type in.

    Before a real meeting, do a test share and check on a second device that this window does not appear.
    """
}
