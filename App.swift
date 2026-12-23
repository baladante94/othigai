import SwiftUI
import Combine
import Carbon.HIToolbox

final class PrompterPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let store = Store.shared
    private var panel: PrompterPanel!
    private var editor: NSWindow!
    private var statusItem: NSStatusItem!
    private let hotKeys = HotKeys()
    private var bag = Set<AnyCancellable>()
    private var hotspotTimer: Timer?
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        buildPanel()
        buildEditor()
        buildStatusItem()
        registerHotKeys()
        _ = Updater.shared

        store.$hideFromCapture.sink { [weak self] hide in
            [self?.panel, self?.editor].forEach { $0?.sharingType = hide ? .none : .readOnly }
        }.store(in: &bag)
        store.$clickThrough.sink { [weak self] in self?.setClickThrough($0) }.store(in: &bag)

        panel.orderFrontRegardless()
        showEditor()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        Transcriber.shared.stop()
        store.save()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showEditor()
        return false
    }

    private func buildPanel() {
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSSize(width: 680, height: 240)
        panel = PrompterPanel(contentRect: NSRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 4, width: size.width, height: size.height),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: 440, height: 140)
        let hosting = NSHostingView(rootView: PrompterView(openEditor: { [weak self] in self?.showEditor() }, hide: { [weak self] in self?.hidePrompter() }, snap: { [weak self] in self?.snapUnderCamera() }))
        hosting.sizingOptions = []
        let container = NSView(frame: NSRect(origin: .zero, size: panel.frame.size))
        let overlay = ResizeOverlay(frame: container.bounds)
        [hosting, overlay].forEach {
            $0.frame = container.bounds
            $0.autoresizingMask = [.width, .height]
            container.addSubview($0)
        }
        panel.contentView = container
        panel.setFrameAutosaveName("prompter")
    }

    private func buildEditor() {
        editor = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        editor.title = "Othigai"
        editor.isReleasedWhenClosed = false
        editor.delegate = self
        editor.contentView = NSHostingView(rootView: EditorView(showPrompter: { [weak self] in
            self?.showPrompter()
            self?.editor.close()
        }))
        editor.center()
        editor.setFrameAutosaveName("editor")
    }

    func showEditor() {
        NSApp.setActivationPolicy(.regular)
        editor.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        store.save()
        NSApp.setActivationPolicy(.accessory)
        DispatchQueue.main.async { NSApp.deactivate() }
    }

    private func setClickThrough(_ on: Bool) {
        hotspotTimer?.invalidate()
        hotspotTimer = nil
        panel.ignoresMouseEvents = on
        guard on else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let overToggle = ClickThroughHotspot.screenFrame?.contains(self.pointer()) ?? false
                if self.panel.ignoresMouseEvents == overToggle { self.panel.ignoresMouseEvents = !overToggle }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        hotspotTimer = timer
    }

    private func showPrompter() { panel.orderFrontRegardless() }

    private func snapUnderCamera() {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? panel.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - panel.frame.width / 2, y: area.maxY - panel.frame.height))
        showPrompter()
    }

    private func togglePlay() {
        showPrompter()
        if store.noteMode {
            store.noteMode = false
        } else {
            store.playing.toggle()
        }
    }

    private func hidePrompter() {
        store.playing = false
        panel.orderOut(nil)
    }

    private func togglePrompter() { panel.isVisible ? hidePrompter() : showPrompter() }

    private func registerHotKeys() {
        let store = self.store
        hotKeys.add(kVK_Space) { [weak self] in self?.togglePlay() }
        hotKeys.add(kVK_ANSI_N) { [weak self] in
            self?.showPrompter()
            store.noteMode.toggle()
        }
        hotKeys.add(kVK_UpArrow) { store.changeSpeed(5) }
        hotKeys.add(kVK_DownArrow) { store.changeSpeed(-5) }
        hotKeys.add(kVK_LeftArrow) { store.jumpRequest.send(-2) }
        hotKeys.add(kVK_RightArrow) { store.jumpRequest.send(2) }
        hotKeys.add(kVK_ANSI_V) { [weak self] in
            self?.showPrompter()
            if !store.appendClipboard() { NSSound.beep() }
        }
        hotKeys.add(kVK_ANSI_R) { store.restart() }
        hotKeys.add(kVK_ANSI_H) { [weak self] in self?.togglePrompter() }
        hotKeys.add(kVK_ANSI_T) { [weak self] in
            self?.showPrompter()
            store.clickThrough.toggle()
        }
        hotKeys.add(kVK_ANSI_L) { [weak self] in
            self?.showPrompter()
            Transcriber.shared.toggle()
        }
        hotKeys.add(kVK_ANSI_D) { [weak self] in self?.snapUnderCamera() }
        if hotKeys.failed > 0 { NSLog("Othigai: %d shortcuts could not be registered", hotKeys.failed) }
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "Othigai")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, _ action: Selector, on: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
            item.state = on ? .on : .off
        }
        add(store.playing ? "Pause  ⌃⌥Space" : "Play  ⌃⌥Space", #selector(menuPlay))
        add(panel.isVisible ? "Hide Prompter  ⌃⌥H" : "Show Prompter  ⌃⌥H", #selector(menuToggle))
        add("Start Again  ⌃⌥R", #selector(menuRestart))
        add("Snap Under Camera  ⌃⌥D", #selector(menuSnap))
        add("Scroll Only While Speaking", #selector(menuVoice), on: store.voiceActivated)
        add("Note Mode  ⌃⌥N", #selector(menuNoteMode), on: store.noteMode)
        add("Click-Through  ⌃⌥T", #selector(menuClickThrough), on: store.clickThrough)
        add("Hide from Screen Sharing", #selector(menuCapture), on: store.hideFromCapture)
        menu.addItem(.separator())
        add("Live Captions  ⌃⌥L", #selector(menuListen), on: Transcriber.shared.running)
        add("Copy Call Transcript", #selector(menuCopyTranscript))
        menu.addItem(.separator())
        add("Add Clipboard to Script  ⌃⌥V", #selector(menuPaste))
        add("Open Othigai…", #selector(menuEdit))
        menu.addItem(.separator())
        add("Check for Updates…  (v\(Updater.shared.version))", #selector(menuCheckUpdates))
        add("Install Updates Automatically", #selector(menuAutoUpdate), on: Updater.shared.installsAutomatically)
        add("Quit Othigai", #selector(menuQuit))
    }

    @objc private func menuPlay() { togglePlay() }
    @objc private func menuNoteMode() { showPrompter(); store.noteMode.toggle() }
    @objc private func menuToggle() { togglePrompter() }
    @objc private func menuRestart() { store.restart() }
    @objc private func menuClickThrough() { store.clickThrough.toggle() }
    @objc private func menuCapture() { store.hideFromCapture.toggle() }
    @objc private func menuListen() { showPrompter(); Transcriber.shared.toggle() }
    @objc private func menuCopyTranscript() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Transcriber.shared.transcript, forType: .string)
    }
    @objc private func menuSnap() { snapUnderCamera() }
    @objc private func menuVoice() { store.voiceActivated.toggle() }
    @objc private func menuPaste() { showPrompter(); if !store.appendClipboard() { NSSound.beep() } }
    @objc private func menuEdit() { showEditor() }
    @objc private func menuCheckUpdates() { Updater.shared.check() }
    @objc private func menuAutoUpdate() { Updater.shared.installsAutomatically.toggle() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    private func buildMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let item = main.addItem(withTitle: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            item.submenu = menu
            return menu
        }
        let appMenu = submenu("Othigai")
        let updates = appMenu.addItem(withTitle: "Check for Updates…", action: #selector(menuCheckUpdates), keyEquivalent: "")
        updates.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Othigai", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = submenu("Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        submenu("Window").addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        NSApp.mainMenu = main
    }
}

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
