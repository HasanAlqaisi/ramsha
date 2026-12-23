import SwiftUI
import AppKit
import ServiceManagement
import Combine

struct RamshaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuPanelView(app: appDelegate, store: appDelegate.store, discovery: appDelegate.store.discovery,
                          queue: appDelegate.queue, receiver: appDelegate.receiver)
        } label: {
            MenuBarGlyph(app: appDelegate)
        }
        .menuBarExtraStyle(.window)
    }
}

/// What the menu bar glyph shows.
enum GlyphState { case idle, sending, offline }

/// The ر with its echo, one colour, so macOS tints it for light and dark menu bars.
/// While sending, the echo turns coral and pulses (35% ↔ 100%, about 1.2 s; held at 35% with Reduce Motion).
/// When My Phone is away, the whole glyph dims to 45%.
struct MenuBarGlyph: View {
    @ObservedObject var app: AppDelegate
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var image: NSImage {
        switch app.glyphState {
        case .sending: return (!reduceMotion && app.sendingPulseBright) ? Self.sendingBright : Self.sendingDim
        case .offline: return Self.offline
        case .idle: return Self.idle
        }
    }

    var body: some View {
        Image(nsImage: image)
            .accessibilityLabel(app.glyphState == .offline ? "Ramsha, your phone is away"
                                : app.glyphState == .sending ? "Ramsha, sending" : "Ramsha")
    }

    private static func load(_ name: String) -> NSImage {
        guard let image = Bundle.main.image(forResource: name) else {
            return NSImage(systemSymbolName: "paperplane", accessibilityDescription: "Ramsha") ?? NSImage()
        }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }
    /// The ر in the menu bar's own colour and its echo in the brand coral. Two colours can't be a template,
    /// so this picks black or white itself: macOS draws it again whenever the menu bar turns light or dark.
    private static func sending(echoOpacity: CGFloat) -> NSImage {
        let letter = load("RamshaGlyph-letterTemplate"), echo = load("RamshaGlyph-echoTemplate")
        let image = NSImage(size: letter.size, flipped: false) { rect in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
                .map { $0 == .darkAqua || $0 == .vibrantDark } ?? false
            tinted(letter, dark ? .white : .black).draw(in: rect)
            tinted(echo, NSColor(Color(hex: dark ? 0xFF8760 : 0xE9643F))).draw(in: rect, from: .zero, operation: .sourceOver, fraction: echoOpacity)
            return true
        }
        image.cacheMode = .never
        return image
    }

    private static func tinted(_ glyph: NSImage, _ color: NSColor) -> NSImage {
        NSImage(size: glyph.size, flipped: false) { rect in
            glyph.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }

    static let idle = load("RamshaGlyph-idleTemplate")
    private static let sendingDim = sending(echoOpacity: 0.35)
    private static let sendingBright = sending(echoOpacity: 1)
    static let offline = load("RamshaGlyph-offlineTemplate")
}

/// Ramsha lives in the menu bar and keeps running, so the clipboard shortcut and the
/// Share menu can send at any time. The main window opens on demand.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    static let sharePasteboard = NSPasteboard.Name("app.tryramsha.ramsha.share")
    private static let didSetUpLoginKey = "Ramsha.didSetUpLoginItem"

    let store = RamshaStore()
    let queue = SendQueue()
    let receiver = ReceiveCoordinator()
    let updates = Updates()
    private let textService = TextServiceProvider()
    /// Saved devices currently online, so waiting items send when theirs comes back.
    private var onlineSaved: Set<String> = [] { didSet { updateGlyph() } }
    /// The menu bar glyph: sending, My Phone away, or normal.
    @Published private(set) var glyphState: GlyphState = .idle
    /// Toggled every 0.6 s while sending to pulse the echo without putting TimelineView in MenuBarExtra's label.
    @Published private(set) var sendingPulseBright = false
    private var glyphPulseTimer: Timer?
    /// Discovery needs a few seconds after launch; until then a phone isn't called away.
    private var discoverySettled = false
    private var isFlushingQueue = false
    private var cancellables = Set<AnyCancellable>()
    @Published private(set) var opensAtLogin = false

    private var mainWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var tourWindow: NSWindow?
    private var reportWindow: NSWindow?
    private var senders: [DirectSender] = [] { didSet { updateGlyph() } }
    private var handledLaunchRequest = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:reply:)),
            forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.registerDefaults()
        MediaShrinker.removeLeftovers()
        NSApp.setActivationPolicy(.accessory)
        store.onDone = { [weak self] in self?.mainWindow?.performClose(nil) }
        // Never lose a send: from the window too, it waits when the phone is away.
        store.onPhoneOffline = { [weak self] files in
            guard let self else { return false }
            self.queueForLater(files, for: self.store.target?.fingerprint)
            return true
        }
        store.onSendToAll = { [weak self] files in self?.sendDirect(files) }
        store.onOpenSettings = { [weak self] in self?.showSettings() }
        store.onOpenTour = { [weak self] in self?.showTour() }
        store.onReportProblem = { [weak self] in self?.showReportProblem() }
        store.onCheckForUpdates = { [weak self] in self?.updates.checkForUpdates() }
        Log.app.info("Ramsha \(Updates.versionString, privacy: .public) started")
        updates.onShowWindow = { [weak self] in
            self?.showInDock()
            NSApp.activate(ignoringOtherApps: true)
        }
        updates.onFinish = { [weak self] in self?.hideFromDockIfNoWindows() }
        updates.start()
        store.discovery.registerServer.handler = receiver
        store.discovery.start()

        store.$transferState
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateGlyph() }
            .store(in: &cancellables)
        store.$savedPhone
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateGlyph() }
            .store(in: &cancellables)
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            self?.discoverySettled = true
            self?.updateGlyph()
        }

        // Send anything waiting as soon as its device shows up on the network.
        store.discovery.$devices
            .receive(on: RunLoop.main)
            .sink { [weak self] devices in
                guard let self else { return }
                let saved = Set(SavedPhone.all().map(\.fingerprint))
                let online = Set(devices.filter { $0.protocolScheme == "https" }.map { $0.fingerprint.uppercased() })
                    .intersection(saved)
                let cameBack = !online.subtracting(self.onlineSaved).isEmpty
                self.onlineSaved = online
                if cameBack { self.flushQueue() }
            }
            .store(in: &cancellables)

        HotKeyShortcut.clipboard.handler = { [weak self] in self?.sendClipboard() }
        HotKeyShortcut.browserTab.handler = { [weak self] in self?.sendBrowserTab() }
        HotKeyShortcut.all.forEach { $0.register() }
        BrowserTab.startTracking()

        // Right-click selected text → Services → Send Text to My Phone.
        textService.onText = { [weak self] text in
            guard let file = ClipboardReader.textFile(text) else { return }
            self?.sendDirect([file])
        }
        NSApp.servicesProvider = textService
        NSUpdateDynamicServices()

        setUpLoginItemOnFirstRun()


        let launchedAtLogin = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == keyAELaunchedAsLogInItem
        if !launchedAtLogin && !handledLaunchRequest {
            // First launch ever: the plane flies to the menu bar, then the window opens.
            WelcomeIntro.playIfFirstLaunch { [weak self] in self?.showMainWindow() }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        store.discovery.stop()
    }

    // MARK: Opening files and ramsha:// links

    /// Files from "Send to Network" or dropped on the app icon: open the picker window.
    func application(_ application: NSApplication, open urls: [URL]) {
        handledLaunchRequest = true
        let files = urls.filter(\.isFileURL)
        if !files.isEmpty {
            if store.transferState.isActive {
                // The window is busy sending, so these get their own bubble.
                sendDirect(TransferFile.expand(urls: files))
                return
            }
            store.setURLs(files)
        }
        store.discovery.refresh()
        showMainWindow(resetState: false)
    }

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        handledLaunchRequest = true
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string), url.scheme == "ramsha" else { return }
        switch url.host {
        case "share":
            let pasteboard = NSPasteboard(name: Self.sharePasteboard)
            sendDirect(ClipboardReader.files(from: pasteboard), emptyMessage: "Nothing to send was shared.")
            pasteboard.clearContents()
        case "clipboard":
            guard confirmExternalSend(
                title: "Send your clipboard?",
                detail: "A link asked Ramsha to send your current clipboard to \(currentSendTargetName)."
            ) else { return }
            sendClipboard()
        case "tab":
            guard confirmExternalSend(
                title: "Send your current browser tab?",
                detail: "A link asked Ramsha to send the address of your front browser tab to \(currentSendTargetName)."
            ) else { return }
            sendBrowserTab()
        case "text":
            // ramsha://text?value=Hello
            if let text = url.queryValues("value").first, let file = ClipboardReader.textFile(text) {
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let preview = trimmed.count > 160 ? String(trimmed.prefix(160)) + "…" : trimmed
                guard confirmExternalSend(
                    title: "Send text from a link?",
                    detail: "A link asked Ramsha to send this text to \(currentSendTargetName):\n\n\(preview)"
                ) else { return }
                sendDirect([file])
            } else {
                sendDirect([], emptyMessage: "There was no text to send.")
            }
        case "send":
            // ramsha://send?path=/Users/me/a.pdf&path=/Users/me/Photos
            let urls = url.queryValues("path").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            let files = TransferFile.expand(urls: urls)
            guard !files.isEmpty else {
                sendDirect([], emptyMessage: "Those files couldn't be found.")
                return
            }
            let shown = urls.prefix(5).map { ($0.path as NSString).abbreviatingWithTildeInPath }
            let extra = urls.count > 5 ? "\n… and \(urls.count - 5) more" : ""
            let summary = files.count == 1 ? "1 file" : "\(files.count) files"
            guard confirmExternalSend(
                title: "Send \(summary) from a link?",
                detail: "A link asked Ramsha to send to \(currentSendTargetName):\n\n\(shown.joined(separator: "\n"))\(extra)"
            ) else { return }
            sendDirect(files)
        case "pair":
            showMainWindow()
            store.showPairing = true
        case "flight":
            WelcomeIntro.play()
        default:
            showMainWindow()
        }
    }

    private var currentSendTargetName: String {
        switch SendTarget.current {
        case .all:
            return "all saved devices"
        case .device:
            return SendTarget.current.savedDevice?.displayName ?? "your phone"
        case .myPhone:
            return SavedPhone.load()?.displayName ?? "your phone"
        }
    }

    /// Requires an explicit click on Send before acting on an externally opened `ramsha://` link.
    /// Cancel is the default button so stray Return/Escape presses can't approve a link.
    private func confirmExternalSend(title: String, detail: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = detail
        alert.addButton(withTitle: "Cancel")
        let sendButton = alert.addButton(withTitle: "Send")
        sendButton.keyEquivalent = ""
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    // MARK: Actions

    func sendClipboard() {
        sendDirect(ClipboardReader.files(from: .general),
                   emptyMessage: "Your clipboard is empty. Copy some text, an image or files, then try again.")
    }

    func sendBrowserTab() {
        Task {
            switch await BrowserTab.currentURL() {
            case .success(let url):
                if let file = ClipboardReader.textFile(url) { sendDirect([file]) }
            case .failure(let failure):
                sendDirect([], emptyMessage: failure.message)
            }
        }
    }

    func chooseFilesAndSend() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Send to My Phone"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK else { return }
        sendDirect(TransferFile.expand(urls: panel.urls))
    }

    /// Sends to a specific saved device, or else to the chosen send target
    /// (My Phone, another saved device, or every saved device).
    func sendDirect(_ files: [TransferFile], to target: SavedPhone? = nil,
                    emptyMessage: String = "Select a readable file and try again.") {
        if target == nil, !files.isEmpty {
            switch SendTarget.current {
            case .all:
                sendOneAfterAnother(files, to: SavedPhone.all())
                return
            case .device:
                startSender(files, to: SendTarget.current.savedDevice, emptyMessage: emptyMessage, then: nil)
                return
            case .myPhone:
                break
            }
        }
        startSender(files, to: target, emptyMessage: emptyMessage, then: nil)
    }

    /// One device at a time, so each gets its own progress bubble.
    private func sendOneAfterAnother(_ files: [TransferFile], to devices: [SavedPhone]) {
        guard let device = devices.first else { return }
        startSender(files, to: device, emptyMessage: "") { [weak self] in
            self?.sendOneAfterAnother(files, to: Array(devices.dropFirst()))
        }
    }

    private func startSender(_ files: [TransferFile], to target: SavedPhone?, emptyMessage: String,
                             then next: (() -> Void)?) {
        let sender = DirectSender(discovery: store.discovery)
        sender.store.target = target
        sender.store.onPhoneOffline = { [weak self] files in
            self?.queueForLater(files, for: target?.fingerprint)
            return self != nil
        }
        sender.onFinish = { [weak self, weak sender] state in
            self?.senders.removeAll { $0 === sender }
            if state != .idle { next?() }
        }
        senders.append(sender)
        sender.start(files: files, emptyMessage: emptyMessage)
    }

    private func updateGlyph() {
        let sending = store.transferState.isActive || !senders.isEmpty
        let away = discoverySettled && store.savedPhone.map { !onlineSaved.contains($0.fingerprint) } == true
        let state: GlyphState = sending ? .sending : away ? .offline : .idle
        if glyphState != state {
            glyphState = state
            updateGlyphPulse()
        }
    }

    private func updateGlyphPulse() {
        if glyphState == .sending && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            guard glyphPulseTimer == nil else { return }
            sendingPulseBright = false
            glyphPulseTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.glyphState == .sending else { return }
                    self.sendingPulseBright.toggle()
                }
            }
        } else {
            glyphPulseTimer?.invalidate()
            glyphPulseTimer = nil
            if sendingPulseBright { sendingPulseBright = false }
        }
    }

    /// Sends a recent item again, to the same device when it's saved (else to My Phone).
    func sendAgain(_ entry: RecentSends.Entry) {
        let files = entry.transferFiles
        guard !files.isEmpty else { return }
        sendDirect(files, to: store.savedDevices.first { $0.fingerprint == entry.deviceFingerprint })
    }

    private func queueForLater(_ files: [TransferFile], for fingerprint: String?) {
        queue.add(files, for: fingerprint)
        // The device may have come back in this very moment; its return wouldn't be noticed again.
        DispatchQueue.main.async { [weak self] in self?.flushQueue() }
    }

    /// Sends waiting items one at a time, each to its device once that device is online.
    func flushQueue() {
        let defaultFingerprint = store.savedPhone?.fingerprint
        guard !isFlushingQueue,
              let item = queue.items.first(where: { onlineSaved.contains($0.deviceFingerprint ?? defaultFingerprint ?? "") })
        else { return }
        let files = item.transferFiles
        guard !files.isEmpty else {
            queue.remove(item.id)
            flushQueue()
            return
        }
        isFlushingQueue = true
        let sender = DirectSender(discovery: store.discovery)
        sender.store.target = item.deviceFingerprint.flatMap { fp in SavedPhone.all().first { $0.fingerprint == fp } }
        sender.store.onPhoneOffline = { _ in true } // stays in the queue
        sender.onFinish = { [weak self, weak sender] state in
            guard let self else { return }
            self.senders.removeAll { $0 === sender }
            self.isFlushingQueue = false
            // If it's queued, the item stays. Look again anyway: its device may be back by now.
            if case .queued = state {} else { self.queue.remove(item.id) }
            self.flushQueue()
        }
        senders.append(sender)
        sender.start(files: files)
    }

    private func makeWindow<Content: View>(title: String, content: Content, size: NSSize? = nil) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.title = title
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        if let size { window.setContentSize(size) }
        window.delegate = self
        window.center()
        return window
    }

    func showMainWindow(resetState: Bool = true) {
        if resetState {
            switch store.transferState {
            case .completed, .failed, .queued: store.clearFiles()
            default: break
            }
        }
        if mainWindow == nil {
            mainWindow = makeWindow(title: "Ramsha", content: PickerView(store: store, discovery: store.discovery))
        }
        showInDock()
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(app: self, store: store, discovery: store.discovery, receiver: receiver, updates: updates)
            settingsWindow = makeWindow(title: "Ramsha Settings", content: view)
        }
        store.discovery.refresh()
        showInDock()
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// The feature tour, in its own window so the demo clips get real room. Starts from the cover each time.
    func showTour() {
        UserDefaults.standard.set(true, forKey: WelcomeTour.seenKey)
        if let window = tourWindow, window.isVisible {
            showInDock()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let view = WelcomeTour { [weak self] in self?.tourWindow?.close() }
        let window = makeWindow(title: "Ramsha Feature Tour", content: view, size: WelcomeTour.size)
        tourWindow = window
        showInDock()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === mainWindow {
            switch store.transferState {
            case .completed, .failed, .queued: store.clearFiles()
            case let state where state.isActive: store.cancelTransfer()
            default: break
            }
        }
        // Let closed windows go (with their views, thumbnails and the tour's video player) so a
        // menu bar app that runs all day stays at its idle size. They're rebuilt on next open;
        // their state lives in the store. Released on the next turn, not mid-close.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if window === self.mainWindow { self.mainWindow = nil }
            if window === self.settingsWindow { self.settingsWindow = nil }
            if window === self.tourWindow { self.tourWindow = nil }
            if window === self.reportWindow { self.reportWindow = nil }
            self.hideFromDockIfNoWindows()
        }
    }

    /// "Report a Problem…": a small window that shows what's attached, then opens a GitHub issue.
    func showReportProblem() {
        if let window = reportWindow {
            showInDock()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let context = Diagnostics.Context(
            savedDevices: store.savedDevices.count,
            hasMyPhone: store.savedPhone != nil,
            devicesOnNetwork: store.discovery.devices.count,
            waitingSends: queue.items.count,
            receiving: receiver.isEnabled)
        let view = ReportProblemView(summary: Diagnostics.summary(context)) { [weak self] in self?.reportWindow?.close() }
        let window = makeWindow(title: "Report a Problem", content: view, size: ReportProblemView.size)
        reportWindow = window
        showInDock()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // MARK: Dock icon

    // Ramsha is a menu bar app, but while one of its windows is open it shows in the Dock and ⌘Tab,
    // so the window can be found again behind other apps. It leaves the Dock when the last one closes.
    func showInDock() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
    }

    func hideFromDockIfNoWindows() {
        guard mainWindow == nil, settingsWindow == nil, tourWindow == nil, reportWindow == nil else { return }
        // Sparkle's own update window counts too.
        if NSApp.windows.contains(where: { $0.isVisible && $0.className.hasPrefix("SU") }) { return }
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Open at Login

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Log.app.error("login item change failed: \(error.localizedDescription, privacy: .public)")
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func setUpLoginItemOnFirstRun() {
        if !UserDefaults.standard.bool(forKey: Self.didSetUpLoginKey) {
            UserDefaults.standard.set(true, forKey: Self.didSetUpLoginKey)
            setOpensAtLogin(true)
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}

extension URL {
    /// All values for a query parameter, e.g. every `path=` in ramsha://send?path=a&path=b.
    func queryValues(_ name: String) -> [String] {
        URLComponents(url: self, resolvingAgainstBaseURL: false)?.queryItems?
            .filter { $0.name == name }.compactMap(\.value) ?? []
    }
}
