import AppKit
import SwiftUI
import Carbon
import os

/// Sends straight to My Phone with a small progress bubble. Falls back to a window
/// when the phone isn't saved yet, a PIN is needed, or the send fails.
/// Used by the Finder shortcut, the clipboard shortcut, the menu bar and the Share menu.
@MainActor
final class DirectSender: NSObject, NSWindowDelegate {
    let store: RamshaStore
    /// Called once with the final state.
    var onFinish: ((TransferState) -> Void)?
    private var window: NSWindow?
    private var hud: NSPanel?
    /// Bubbles on screen, so a new one goes below them instead of on top.
    private static var openHUDs: [NSPanel] = []
    private let dismissTimer = HoverPausableTimer()
    private var lastHUDLayoutKey: Int = -1
    private var finished = false

    init(discovery: NetworkDiscovery) {
        store = RamshaStore(discovery: discovery)
        super.init()
        store.isPhoneShortcut = true
        store.onDone = { [weak self] in self?.finish() }
        store.onShortcutStateChange = { [weak self] state in
            guard let self else { return }
            switch state {
            case .failed, .pinRequired:
                self.dismissTimer.cancel()
                self.closeHUD()
                self.showWindow()
            case .completed:
                // First-time setup keeps its window so the "you're all set" tip is seen.
                if self.window?.isVisible != true {
                    self.dismissTimer.schedule(after: 1.8) { [weak self] in self?.finish() }
                }
            case .queued:
                if self.window?.isVisible != true {
                    self.dismissTimer.schedule(after: 4.0) { [weak self] in self?.finish() }
                }
            default:
                self.dismissTimer.cancel()
            }
            let key = Self.hudLayoutKey(for: state)
            if self.hud != nil, key != self.lastHUDLayoutKey {
                self.lastHUDLayoutKey = key
                DispatchQueue.main.async { [weak self] in self?.layoutHUD() }
            }
        }
    }

    private static func hudLayoutKey(for state: TransferState) -> Int {
        switch state {
        case .idle: return 0
        case .findingPhone: return 1
        case .preparing: return 2
        case .waitingForAcceptance: return 3
        case .pinRequired: return 4
        case .uploading: return 5
        case .completed: return 6
        case .queued: return 7
        case .failed: return 8
        case .waitingTurn: return 9
        }
    }

    func start(files: [TransferFile], emptyMessage: String = "Select a readable file in Finder and try again.") {
        store.setFiles(files)
        guard !files.isEmpty else {
            store.transferState = .failed(message: emptyMessage)
            return
        }
        store.discovery.start()
        if store.savedPhone == nil {
            showWindow()
        } else {
            showHUD()
            store.findSavedPhone()
        }
    }

    func cancel() {
        dismissTimer.reset()
        store.cancelTransfer()
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        dismissTimer.reset()
        closeHUD()
        window?.delegate = nil
        window?.close()
        window = nil
        onFinish?(store.transferState)
    }

    func windowWillClose(_ notification: Notification) {
        if case .uploading = store.transferState { store.cancelTransfer() }
        if case .waitingForAcceptance = store.transferState { store.cancelTransfer() }
        DispatchQueue.main.async { self.finish() }
    }

    private func showHUD() {
        let host = NSHostingView(rootView: SendHUDView(
            store: store,
            onCancel: { [weak self] in self?.cancel() },
            onHoverChange: { [weak self] hovered in self?.dismissTimer.setHovered(hovered) }
        ))
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 312, height: 76),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        hud = panel
        lastHUDLayoutKey = Self.hudLayoutKey(for: store.transferState)
        layoutHUD(anchorTopRight: true)
        Self.openHUDs.append(panel)
        panel.orderFrontRegardless()
    }

    private func layoutHUD(anchorTopRight: Bool = false) {
        guard let panel = hud, let host = panel.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        if anchorTopRight, let screen = NSScreen.main?.visibleFrame {
            var frame = NSRect(x: screen.maxX - size.width - 16,
                               y: screen.maxY - size.height - 16,
                               width: size.width, height: size.height)
            for other in Self.openHUDs.map(\.frame).sorted(by: { $0.maxY > $1.maxY }) where other.intersects(frame) {
                frame.origin.y = other.minY - 8 - size.height
            }
            panel.setFrame(frame, display: true)
        } else if abs(panel.frame.width - size.width) > 0.5 || abs(panel.frame.height - size.height) > 0.5 {
            let frame = panel.frame
            panel.setFrame(NSRect(x: frame.maxX - size.width,
                                  y: frame.maxY - size.height,
                                  width: size.width, height: size.height), display: true)
        }
    }

    private func closeHUD() {
        dismissTimer.reset()
        lastHUDLayoutKey = -1
        hud?.orderOut(nil)
        Self.openHUDs.removeAll { $0 === hud }
        hud = nil
    }

    private func showWindow() {
        if window == nil {
            let host = NSHostingController(rootView: PickerView(store: store, discovery: store.discovery))
            let window = NSWindow(contentViewController: host)
            window.title = "Send to My Phone"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.level = .floating
            window.delegate = self
            window.center()
            self.window = window
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Clipboard

enum ClipboardReader {
    /// Turns pasteboard contents into files to send: copied files, an image, or text (sent as a LocalSend message).
    static func files(from pasteboard: NSPasteboard) -> [TransferFile] {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            return TransferFile.expand(urls: urls)
        }
        if let png = imagePNG(from: pasteboard) {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
            if let url = write(png, name: "Clipboard Image \(formatter.string(from: Date())).png"),
               let file = try? TransferFile(url: url) {
                return [file]
            }
        }
        if let text = pasteboard.string(forType: .string), let file = textFile(text) {
            return [file]
        }
        return []
    }

    /// Text sent as a LocalSend message: the phone shows it, with a button to copy or open a link.
    static func textFile(_ text: String) -> TransferFile? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = write(Data(trimmed.utf8), name: "Text.txt"),
              var file = try? TransferFile(url: url) else { return nil }
        file.preview = trimmed
        return file
    }

    private static func imagePNG(from pasteboard: NSPasteboard) -> Data? {
        if let png = pasteboard.data(forType: .png) { return png }
        guard let image = NSImage(pasteboard: pasteboard),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private static func write(_ data: Data, name: String) -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("Ramsha", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let url = dir.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}

// MARK: - Global hotkey (Carbon; needs no Accessibility permission)

final class GlobalHotKey {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var installed = false
    private var ref: EventHotKeyRef?

    /// Returns nil when another app already owns the combination.
    init?(keyCode: UInt32, modifiers: UInt32, id: UInt32, handler: @escaping () -> Void) {
        Self.installHandlerIfNeeded()
        let hotKeyID = EventHotKeyID(signature: OSType(0x51534E44), id: id) // 'QSND'
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, ref != nil else { return nil }
        Self.handlers[id] = handler
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
    }

    private static func installHandlerIfNeeded() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            let id = hotKeyID.id
            DispatchQueue.main.async { GlobalHotKey.handlers[id]?() }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
