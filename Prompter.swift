import SwiftUI
import Combine

final class ScrollingTextView: NSScrollView {
    let text = NSTextView(usingTextLayoutManager: false)
    private var timer: Timer?
    private var last: TimeInterval = 0
    private var position: CGFloat = 0
    private var bag = Set<AnyCancellable>()
    private var rendered: Script?
    private var renderedSize = 0.0

    init() {
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = false
        automaticallyAdjustsContentInsets = false
        text.isEditable = false
        text.isSelectable = false
        text.drawsBackground = false
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 18, height: 10)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        documentView = text

        let store = Store.shared
        store.$playing.removeDuplicates().sink { [weak self] in self?.setRunning($0) }.store(in: &bag)
        store.restartRequest.sink { [weak self] in self?.scroll(toY: 0) }.store(in: &bag)
        store.jumpRequest.sink { [weak self] lines in
            guard let self else { return }
            self.scroll(toY: self.contentView.bounds.origin.y + CGFloat(lines * Store.shared.fontSize * 1.4))
        }.store(in: &bag)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        fitText()
        let bottom = bounds.height * 0.75
        if contentInsets.bottom != bottom { contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: bottom, right: 0) }
    }

    private func fitText() {
        let width = contentView.bounds.width
        guard width > 0, let container = text.textContainer, let manager = text.layoutManager else { return }
        if let storage = text.textStorage, ScriptText.fitImages(storage, width: imageWidth) {
            manager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
        }
        if text.frame.width != width { text.setFrameSize(NSSize(width: width, height: text.frame.height)) }
        manager.ensureLayout(for: container)
        let height = ceil(manager.usedRect(for: container).height + text.textContainerInset.height * 2)
        if abs(text.frame.height - height) > 0.5 { text.setFrameSize(NSSize(width: width, height: height)) }
    }

    private var maxY: CGFloat { max(0, text.frame.height + contentInsets.bottom - contentView.bounds.height) }

    private func scroll(toY y: CGFloat) {
        position = min(maxY, max(0, y))
        contentView.scroll(to: NSPoint(x: 0, y: position))
        reflectScrolledClipView(contentView)
    }

    func render(_ script: Script?, size: Double) {
        if script == rendered && size == renderedSize && text.textStorage?.length != 0 { return }
        rendered = script
        renderedSize = size
        let style = NSMutableParagraphStyle()
        style.lineSpacing = size * 0.25
        style.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.9)
        shadow.shadowBlurRadius = 3
        var content = script.map(ScriptText.load) ?? NSMutableAttributedString()
        if content.length == 0 { content = NSMutableAttributedString(string: "Nothing here yet. Switch to Note and type or paste.") }
        ScriptText.style(content, [
            .font: NSFont.systemFont(ofSize: size, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: style,
            .shadow: shadow,
        ])
        _ = ScriptText.fitImages(content, width: imageWidth)
        text.textStorage?.setAttributedString(content)
        needsLayout = true
    }

    private var imageWidth: CGFloat { max(100, contentView.bounds.width - 48) }

    private func setRunning(_ running: Bool) {
        timer?.invalidate()
        timer = nil
        guard running else { return }
        position = contentView.bounds.origin.y
        last = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let delta = now - last
        last = now
        if Store.shared.voiceActivated && !VoiceGate.shared.hearing { return }
        let actual = contentView.bounds.origin.y
        if abs(actual - position) > 2 { position = actual }
        scroll(toY: position + CGFloat(Store.shared.speed * delta))
        if position >= maxY { Store.shared.playing = false }
    }
}

struct ScriptScroller: NSViewRepresentable {
    let script: Script?
    let size: Double

    func makeNSView(context: Context) -> ScrollingTextView { ScrollingTextView() }
    func updateNSView(_ view: ScrollingTextView, context: Context) { view.render(script, size: size) }
}

struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).frame(width: 24, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct PrompterView: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var transcriber = Transcriber.shared
    @ObservedObject var gate = VoiceGate.shared
    let openEditor: () -> Void
    let hide: () -> Void
    let snap: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            topBar
            controlBar
            content
            if transcriber.running || transcriber.notice != nil { captionStrip }
        }
        .foregroundStyle(.white)
        .tint(.orange)
        .background(Color.black.opacity(store.opacity))
        .environment(\.colorScheme, .dark)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.18)))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 9))
                .opacity(0.45)
                .padding(5)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }

    private var topBar: some View {
        HStack(spacing: 6) {
            IconButton(symbol: "xmark", help: "Hide (⌃⌥H)", action: hide)
            Menu {
                ForEach(store.scripts) { script in
                    Button(script.title.isEmpty ? "Untitled" : script.title) { store.selection = script.id }
                }
                Divider()
                Button("New Note") {
                    store.addScript()
                    store.noteMode = true
                }
            } label: {
                Text(store.current?.title ?? "Othigai").font(.caption).lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .frame(maxWidth: 150, alignment: .leading)
            .opacity(0.8)
            .help("Switch script")
            WindowDragArea()
                .frame(maxWidth: .infinity, maxHeight: 22)
                .overlay(Capsule().fill(.white.opacity(0.25)).frame(width: 36, height: 4).allowsHitTesting(false))
                .help("Drag to move")
            Picker("Mode", selection: $store.noteMode) {
                Text("Prompter").tag(false)
                Text("Note").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help("Switch mode (⌃⌥N)")
            clickThroughButton
            IconButton(symbol: "arrow.up.to.line", help: "Snap under the camera (⌃⌥D)", action: snap)
            listenButton
            IconButton(symbol: "doc.on.clipboard", help: "Add what you copied to the end (⌃⌥V)") { store.appendClipboard() }
            IconButton(symbol: "square.and.pencil", help: "Edit scripts", action: openEditor)
        }
        .padding(.horizontal, 8)
        .padding(.top, 5)
        .padding(.bottom, 2)
        .background(WindowDragArea())
        .background(.white.opacity(0.07))
    }

    private var clickThroughButton: some View {
        Button { store.clickThrough.toggle() } label: {
            Image(systemName: store.clickThrough ? "cursorarrow.rays" : "cursorarrow")
                .frame(width: 26, height: 22)
                .background(store.clickThrough ? Color.orange : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(store.clickThrough ? Color.black : Color.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(ClickThroughHotspot())
        .help(store.clickThrough ? "Click-through is on. Click to turn off (⌃⌥T)" : "Click-through: use the apps behind (⌃⌥T)")
        .accessibilityLabel(store.clickThrough ? "Turn click-through off" : "Turn click-through on")
    }

    private var listenButton: some View {
        Button { transcriber.toggle() } label: {
            Image(systemName: transcriber.running ? "waveform.circle.fill" : "waveform")
                .frame(width: 26, height: 22)
                .background(transcriber.running ? Color.orange : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                .foregroundStyle(transcriber.running ? Color.black : Color.white)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(transcriber.running ? "Stop live captions (⌃⌥L)" : "Live captions of you and the call, on this Mac only (⌃⌥L)")
    }

    private var captionStrip: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let notice = transcriber.notice {
                Text(notice).font(.caption2).foregroundStyle(.orange)
            }
            ForEach(transcriber.captions.suffix(2)) { line in
                Text("\(line.who): \(line.text)").font(.caption).opacity(0.7).lineLimit(2)
            }
            ForEach(["Them", "You"], id: \.self) { who in
                if let live = transcriber.partials[who] {
                    Text("\(who): \(live)").font(.caption).lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.white.opacity(0.07))
    }

    private var controlBar: some View {
        HStack(spacing: 4) {
            Image(systemName: "circle.lefthalf.filled").font(.caption).opacity(0.7)
            Slider(value: $store.opacity, in: 0.05...1)
                .controlSize(.small)
                .frame(minWidth: 60, maxWidth: 130)
                .help("Transparency")
            if store.clickThrough {
                Text("Click-through on").font(.caption2).foregroundStyle(.orange).lineLimit(1)
            }
            Spacer(minLength: 4)
            if !store.noteMode {
                IconButton(symbol: store.voiceActivated ? "mic.fill" : "mic.slash", help: store.voiceActivated ? "Scrolls only while you speak. Click to turn off" : "Scroll only while you speak") { store.voiceActivated.toggle() }
                    .foregroundStyle(store.voiceActivated ? (gate.hearing ? Color.green : Color.orange) : Color.white)
                IconButton(symbol: "backward.end.fill", help: "Start again (⌃⌥R)") { store.restart() }
                IconButton(symbol: store.playing ? "pause.fill" : "play.fill", help: "Play or pause (⌃⌥Space)") { store.playing.toggle() }
                IconButton(symbol: "minus", help: "Slower (⌃⌥↓)") { store.changeSpeed(-5) }
                Text("\(Int(store.speed))").font(.caption.monospacedDigit()).frame(minWidth: 24)
                IconButton(symbol: "plus", help: "Faster (⌃⌥↑)") { store.changeSpeed(5) }
            }
            IconButton(symbol: "textformat.size.smaller", help: "Smaller text") { store.changeFont(-2) }
            IconButton(symbol: "textformat.size.larger", help: "Larger text") { store.changeFont(2) }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 3)
        .background(.white.opacity(0.07))
    }

    @ViewBuilder private var content: some View {
        if !store.noteMode {
            ScriptScroller(script: store.current, size: store.fontSize)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        } else if let script = store.current {
            RichEditor(script: script, size: store.noteFontSize, onDark: true).id(script.id)
        } else {
            Text("No script. Choose New Note from the title menu.").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
