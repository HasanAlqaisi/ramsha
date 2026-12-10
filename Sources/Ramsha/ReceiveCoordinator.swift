import AppKit
import SwiftUI
import Combine

/// Receiving on the Mac: asks before accepting, shows progress, and saves to Downloads.
@MainActor
final class ReceiveCoordinator: ObservableObject, IncomingTransferHandler {
    enum Panel {
        case none
        case request(sender: String, summary: String, names: String)
        case message(sender: String, text: String, copied: Bool)
        case progress(sender: String, fileCount: Int, received: Int64, total: Int64)
        case done(sender: String, saved: [URL])
        case cancelled(sender: String)
    }

    private static let enabledKey = "Ramsha.receiveEnabled"
    @Published var isEnabled: Bool = UserDefaults.standard.object(forKey: ReceiveCoordinator.enabledKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Self.enabledKey) }
    }
    @Published private(set) var panel: Panel = .none {
        didSet {
            if Log.caseName(panel) != Log.caseName(oldValue) {
                Log.receive.info("receive \(Log.caseName(self.panel), privacy: .public)")
            }
        }
    }

    private var pendingDecision: (@Sendable (IncomingDecision) -> Void)?
    private var window: NSPanel?
    private let dismissTimer = HoverPausableTimer()
    private var activeSender = ""
    private var activeCount = 0

    var saveFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    }

    // MARK: IncomingTransferHandler

    func decide(_ request: IncomingPrepare, peerFingerprint: String?,
                completion: @escaping @Sendable (IncomingDecision) -> Void) {
        guard isEnabled, pendingDecision == nil else {
            completion(.decline)
            return
        }
        let sender = request.info.alias
        if let text = request.messageText {
            completion(.message)
            let copy = Settings.flag(Settings.autoCopyKey) && isOwnDevice(request, peerFingerprint: peerFingerprint)
            if copy {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
            show(.message(sender: sender, text: text, copied: copy), autoHideAfter: copy ? 6 : nil)
            return
        }
        pendingDecision = completion
        activeSender = sender
        activeCount = request.files.count
        if Settings.flag(Settings.autoAcceptKey) && isOwnDevice(request, peerFingerprint: peerFingerprint) {
            answer(accept: true) // your own phone: no need to ask
        } else {
            askToAccept(request)
        }
    }

    /// True only when the TLS connection itself proved possession of a saved device's certificate
    /// (and it matches any fingerprint claimed in the request payload).
    private func isOwnDevice(_ request: IncomingPrepare, peerFingerprint: String?) -> Bool {
        guard let peerFingerprint = peerFingerprint?.uppercased(), !peerFingerprint.isEmpty else { return false }
        if let claimed = request.info.fingerprint?.uppercased(), !claimed.isEmpty, claimed != peerFingerprint {
            return false
        }
        return SavedPhone.all().contains { $0.fingerprint.uppercased() == peerFingerprint }
    }

    private func askToAccept(_ request: IncomingPrepare) {
        let names = request.files.values.map(\.fileName).sorted()
        let summary = names.count == 1 ? "1 file" : "\(names.count) files"
        let shown = names.count > 3 ? Array(names.prefix(2)) + ["\(names.count - 2) more"] : names
        let list = shown.count > 1 ? shown.dropLast().joined(separator: ", ") + " and " + shown.last! : (shown.first ?? "")
        show(.request(sender: activeSender, summary: summary, names: list), autoHideAfter: nil)
        NSSound(named: "Glass")?.play()

        // Decline automatically if nobody answers within a minute (pauses while hovered).
        dismissTimer.schedule(after: 60) { [weak self] in
            self?.answer(accept: false)
        }
    }

    func handle(_ event: ReceiveEvent) {
        switch event {
        case .started(_, let sender, let count, _):
            activeSender = sender
            activeCount = count
            show(.progress(sender: sender, fileCount: count, received: 0, total: 0), autoHideAfter: nil)
        case .progress(_, let received, let total):
            if case .progress = panel {
                panel = .progress(sender: activeSender, fileCount: activeCount,
                                  received: Int64(received), total: Int64(total))
            }
        case .finished(_, let sender, let saved):
            ReceivedFiles.shared.record(saved, from: sender)
            show(.done(sender: sender, saved: saved), autoHideAfter: 8)
            NSSound(named: "Glass")?.play()
        case .cancelled(_, let sender):
            show(.cancelled(sender: sender), autoHideAfter: 4)
        }
    }

    // MARK: Actions

    func answer(accept: Bool) {
        dismissTimer.cancel()
        guard let decide = pendingDecision else { return }
        pendingDecision = nil
        if accept {
            decide(.accept(saveTo: saveFolder))
            show(.progress(sender: activeSender, fileCount: activeCount, received: 0, total: 0), autoHideAfter: nil)
        } else {
            decide(.decline)
            close()
        }
    }

    func showInFinder(_ urls: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(urls.isEmpty ? [saveFolder] : urls)
        close()
    }

    func setHovered(_ hovered: Bool) {
        dismissTimer.setHovered(hovered)
    }

    func close() {
        dismissTimer.reset()
        panel = .none
        window?.orderOut(nil)
    }

    // MARK: Panel window

    private func show(_ newPanel: Panel, autoHideAfter seconds: Double? = nil) {
        dismissTimer.cancel()
        panel = newPanel
        if window == nil {
            let host = NSHostingView(rootView: ReceivePanelView(coordinator: self))
            // The hidden title bar shouldn't push the content down or pad the window.
            if #available(macOS 13.3, *) { host.safeAreaRegions = [] }
            // Titled (with the title bar hidden) so VoiceOver can reach the buttons and Return works.
            let panelWindow = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
                                      styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                                      backing: .buffered, defer: false)
            panelWindow.titlebarAppearsTransparent = true
            panelWindow.titleVisibility = .hidden
            panelWindow.title = "Ramsha"
            for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
                panelWindow.standardWindowButton(button)?.isHidden = true
            }
            panelWindow.contentView = host
            panelWindow.isOpaque = false
            panelWindow.backgroundColor = .clear
            panelWindow.hasShadow = true
            panelWindow.level = .floating
            panelWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panelWindow.isMovableByWindowBackground = true
            panelWindow.isReleasedWhenClosed = false
            panelWindow.becomesKeyOnlyIfNeeded = true
            window = panelWindow
        }
        layout()
        window?.orderFrontRegardless()
        if let seconds {
            dismissTimer.schedule(after: seconds) { [weak self] in
                self?.close()
            }
        }
    }

    private func layout() {
        guard let window, let host = window.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? .zero
        // Sits under the sending bubble's spot so both can show at once.
        window.setFrame(NSRect(x: screen.maxX - size.width - 16, y: screen.maxY - size.height - 100,
                               width: size.width, height: size.height), display: true)
    }
}

/// The receive pop-up: plum, because it's arriving. 320 wide.
private struct ReceivePanelView: View {
    @ObservedObject var coordinator: ReceiveCoordinator

    private var plumButton: CapsuleButtonStyle {
        CapsuleButtonStyle(kind: .incoming, height: RamshaMetrics.buttonSmall)
    }
    private var secondaryButton: CapsuleButtonStyle {
        CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RamshaMetrics.popUpRadius, style: .continuous)
        content
            .padding(16)
            .frame(width: RamshaMetrics.receivePopUpWidth, alignment: .leading)
            .background(WindowGlassBackground(cornerRadius: RamshaMetrics.popUpRadius))
            .background(PanelHoverTracker { coordinator.setHovered($0) })
            .clipShape(shape)
            .overlay(shape.strokeBorder(Brand.edge, lineWidth: 1).allowsHitTesting(false))
            .foregroundColor(Brand.ink)
            .tint(Brand.incoming)
    }

    @ViewBuilder
    private var content: some View {
        switch coordinator.panel {
        case .none:
            EmptyView()

        case .request(let sender, let summary, let names):
            VStack(alignment: .leading, spacing: 0) {
                header("\(sender) wants to send", summary)
                Text(names)
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                Label("Saves to Downloads", systemImage: "square.and.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Brand.inkSoft)
                    .padding(.top, 8)
                buttons {
                    Button("Decline") { coordinator.answer(accept: false) }
                        .buttonStyle(secondaryButton)
                    Button("Accept") { coordinator.answer(accept: true) }
                        .buttonStyle(CapsuleButtonStyle(kind: .incoming, height: RamshaMetrics.buttonSmall, returnHint: true))
                        .keyboardShortcut(.defaultAction)
                }
            }

        case .message(let sender, let text, let copied):
            VStack(alignment: .leading, spacing: 0) {
                header(copied ? "Copied from \(sender)" : "Message from \(sender)",
                       copied ? "Ready to paste with ⌘V" : nil)
                ScrollView {
                    Text(text)
                        .font(.system(size: 13))
                        .foregroundColor(Brand.ink)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .groupSurface(cornerRadius: 10)
                .padding(.top, 12)
                buttons {
                    Button("Close") { coordinator.close() }
                        .buttonStyle(secondaryButton)
                    if let url = link(in: text) {
                        Button("Open Link") { NSWorkspace.shared.open(url); coordinator.close() }
                            .buttonStyle(secondaryButton)
                    }
                    Button("Copy") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        coordinator.close()
                    }
                    .buttonStyle(plumButton)
                    .keyboardShortcut(.defaultAction)
                }
            }

        case .progress(let sender, let count, let received, let total):
            let fraction = total > 0 ? Double(received) / Double(total) : 0
            VStack(alignment: .leading, spacing: 0) {
                header("Receiving from \(sender)", count == 1 ? "1 file" : "\(count) files")
                GlowProgressBar(value: fraction, fill: AnyShapeStyle(Brand.incoming))
                    .padding(.top, 14)
                HStack {
                    if total > 0 {
                        Text("\(ByteCountFormatter.string(fromByteCount: received, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Brand.inkSoft)
                    }
                    Spacer()
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
                .frame(height: 14)
                .padding(.top, 6)
            }
            .accessibilityElement(children: .combine)

        case .done(let sender, let saved):
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    ThumbnailStack(urls: saved.prefix(2).map { $0 })
                    titles(saved.count == 1 ? "Saved \(saved[0].lastPathComponent)" : "Saved \(saved.count) files",
                           "From \(sender) · in Downloads")
                }
                .frame(height: 40)
                buttons {
                    Button("Close") { coordinator.close() }
                        .buttonStyle(secondaryButton)
                    Button("Show in Finder") { coordinator.showInFinder(saved) }
                        .buttonStyle(plumButton)
                }
            }

        case .cancelled(let sender):
            header("\(sender) cancelled the transfer", nil, symbol: "xmark")
        }
    }

    private func header(_ title: String, _ detail: String?, symbol: String = "arrow.down") -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Brand.accent)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Brand.incoming.opacity(0.16)))
                .accessibilityHidden(true)
            titles(title, detail)
        }
        .frame(height: 40)
    }

    private func titles(_ title: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.brandHeadline)
                .foregroundColor(Brand.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            if let detail {
                Text(detail)
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func buttons<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            content()
        }
        .padding(.top, 14)
    }

    /// The first web link in the text, if any.
    private func link(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        return detector.matches(in: text, options: [], range: range)
            .compactMap(\.url)
            .first { ["http", "https"].contains($0.scheme?.lowercased() ?? "") }
    }
}
