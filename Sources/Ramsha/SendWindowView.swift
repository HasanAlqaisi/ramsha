import SwiftUI
import AppKit
import QuickLookThumbnailing

// MARK: - Window

/// The main window: 380 wide, no card inside. The window glass is the surface.
struct PickerView: View {
    @ObservedObject var store: RamshaStore
    @ObservedObject var discovery: NetworkDiscovery
    @State private var showManualIP = false
    @State private var showShortcutHelp = false
    @State private var isDropTargeted = false
    @AppStorage(WelcomeTour.seenKey) private var didSeeWelcome = false
    @State private var pendingForget: PendingForget?

    private struct PendingForget {
        let name: String
        let message: String
        let confirm: () -> Void
    }

    // The tour opens only on request (gear menu, Settings, or the tip after the first send),
    // so first run goes straight to finding the phone.

    private var myPhoneDevice: LocalSendDevice? {
        discovery.devices.first { store.isSavedPhone($0) }
    }
    private var otherDevices: [LocalSendDevice] {
        discovery.devices.filter { !store.isSavedPhone($0) }
    }

    var body: some View {
        VStack(spacing: 0) {
            switch store.transferState {
            case .idle: idleView
            default: TransferStateView(store: store)
            }
        }
        .frame(width: RamshaMetrics.mainWindowWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(WindowGlassBackground())
        .overlay(alignment: .topTrailing) {
            // The settings button shares the title bar row with the window buttons.
            if !store.isPhoneShortcut { topBar.offset(y: -28) }
        }
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { handleDrop(providers: $0) }
        .background(
            // Esc closes the window while nothing is in progress.
            Button("") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .frame(width: 0, height: 0)
                .disabled(store.transferState != .idle)
        )
        .sheet(isPresented: $showShortcutHelp) {
            ShortcutHelpView { showShortcutHelp = false }
        }
        .onChange(of: store.savedPhone?.fingerprint) { fingerprint in
            // Just paired the first phone: show what else Ramsha can do.
            if fingerprint != nil, store.savedDevices.count <= 1, !didSeeWelcome, !store.isPhoneShortcut {
                store.onOpenTour?()
            }
        }
        .sheet(isPresented: $store.showPairing) {
            PairingSheet(store: store) { store.showPairing = false }
        }
        .sheet(isPresented: $store.showAddDevice) {
            AddDeviceSheet(store: store, discovery: discovery) {
                store.showAddDevice = false
                // Let this sheet close before the QR one opens.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { store.showPairing = true }
            } onClose: {
                store.showAddDevice = false
            }
        }
        .alert(
            "Forget \(pendingForget?.name ?? "this device")?",
            isPresented: Binding(
                get: { pendingForget != nil },
                set: { if !$0 { pendingForget = nil } }
            ),
            presenting: pendingForget
        ) { target in
            Button("Forget", role: .destructive) {
                target.confirm()
            }
            Button("Cancel", role: .cancel) {}
        } message: { target in
            Text(target.message)
        }
    }

    // MARK: Top bar (leaves room for the window's traffic lights)

    private var topBar: some View {
        HStack { Spacer() }
        .frame(width: 120)
        .overlay(alignment: .trailing) {
            Menu {
                if let openSettings = store.onOpenSettings {
                    Button("Settings…", action: openSettings)
                    Divider()
                }
                Button("Add a Device…") { store.showAddDevice = true }
                Button("Pair a Phone with QR Code…") { store.showPairing = true }
                Button("Keyboard Shortcut…") { showShortcutHelp = true }
                if let openTour = store.onOpenTour {
                    Button("Feature Tour…", action: openTour)
                }
                Button(showManualIP ? "Hide Connect by IP Address" : "Connect by IP Address…") {
                    withAnimation(.easeOut(duration: 0.2)) { showManualIP.toggle() }
                }
                if let phone = store.savedPhone {
                    Divider()
                    Button("Choose a Different Phone…") {
                        let name = myPhoneDevice?.alias ?? phone.displayName
                        pendingForget = PendingForget(
                            name: name,
                            message: "Ramsha will stop remembering \(name) as your phone. You can save or pair it again anytime."
                        ) {
                            store.forgetMyPhone()
                        }
                    }
                }
                Divider()
                if let check = store.onCheckForUpdates {
                    Button("Check for Updates…", action: check)
                }
                if let report = store.onReportProblem {
                    Button("Report a Problem…", action: report)
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .foregroundColor(Brand.inkSoft)
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .tint(Brand.inkSoft)
            .fixedSize()
            .help("More options")
            .accessibilityLabel("More options")
            .padding(.trailing, 14)
        }
        .frame(height: 28)
    }

    // MARK: Idle

    private var idleView: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Without a saved phone (shortcut window during setup) the chosen files show on their own.
            if !store.files.isEmpty && store.savedPhone == nil && store.isPhoneShortcut {
                FileRow(store: store, isDropTargeted: isDropTargeted)
            }

            if store.savedPhone == nil {
                OnboardingView(store: store, discovery: discovery) {
                    withAnimation(.easeOut(duration: 0.2)) { showManualIP.toggle() }
                }
            } else {
                PhoneDropArea(store: store, discovery: discovery, isDropTargeted: isDropTargeted)
            }

            if !store.isPhoneShortcut {
                otherDevicesList
                if store.savedPhone != nil { shortcutTip }
            }

            if showManualIP { manualIPField }

            if let error = store.enrollError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.brandDetail)
                    .foregroundColor(Brand.failed)
            }
            if let status = discovery.statusMessage {
                Label(status, systemImage: "wifi.exclamationmark")
                    .font(.brandDetail)
                    .foregroundColor(Brand.waitingText)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, store.isPhoneShortcut ? 20 : 4)
        .padding(.bottom, 20)
    }

    /// One quiet line at the bottom; click it to change the shortcut.
    private var shortcutTip: some View {
        Button { showShortcutHelp = true } label: {
            HStack(spacing: 6) {
                Text("Faster: select files in Finder and press")
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                GlassKeyCaps(keys: ShortcutStatus.current().keys)
            }
            .frame(maxWidth: .infinity, minHeight: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Change the shortcut")
    }

    @ViewBuilder
    private var otherDevicesList: some View {
        let others = store.savedPhone == nil ? [] : otherDevices
        if !others.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Other devices")
                    .font(.brandEyebrow)
                    .foregroundColor(Brand.inkSoft)
                    .frame(height: 20, alignment: .top)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(others.enumerated()), id: \.element.id) { index, device in
                            DeviceRowView(device: device, disabled: store.files.isEmpty,
                                          isSaved: device.protocolScheme == "https" ? store.isSaved(device) : nil,
                                          onSave: { store.addSavedDevice(device) },
                                          onMakeMyPhone: { store.makeMyPhone(device) },
                                          onForget: { requestForget(device: device) }) {
                                store.selectDevice(device)
                            }
                            if index < others.count - 1 {
                                Rectangle().fill(Brand.separator).frame(height: 1)
                            }
                        }
                    }
                }
                .frame(maxHeight: 160)
                .fixedSize(horizontal: false, vertical: others.count <= 3)
            }
        }
    }

    private func requestForget(device: LocalSendDevice) {
        let fingerprint = device.fingerprint.uppercased()
        pendingForget = PendingForget(
            name: device.alias,
            message: "Ramsha will stop remembering \(device.alias). You can save it again anytime."
        ) {
            SavedPhone.remove(fingerprint)
        }
    }

    private var manualIPField: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Can't see your phone? Type the IP address shown in LocalSend on your phone.")
                .font(.brandDetail)
                .foregroundColor(Brand.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField("For example 192.168.1.42", text: $store.manualIP)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { store.addManualIP() }
                Button(store.isProbingManualIP ? "Checking…" : "Add") { store.addManualIP() }
                    .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                    .disabled(store.isProbingManualIP || store.manualIP.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let err = store.manualIPError {
                Text(err).font(.brandDetail).foregroundColor(Brand.failed)
            }
        }
        .transition(.opacity)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard !store.transferState.isActive else { return false } // would swap the files under a running send
        var collected: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            provider.loadItem(forTypeIdentifier: "public.file-url", options: nil) { item, _ in
                defer { group.leave() }
                if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                    collected.append(url)
                } else if let url = item as? URL {
                    collected.append(url)
                }
            }
        }
        group.notify(queue: .main) {
            if !collected.isEmpty { store.setURLs(collected) }
        }
        return true
    }
}

// MARK: - Files

/// The chosen files: thumbnails, names and size, Change… and remove.
struct FileRow: View {
    @ObservedObject var store: RamshaStore
    var isDropTargeted = false

    private var title: String {
        if isDropTargeted { return "Let go to replace" }
        guard let first = store.files.first else { return "" }
        return store.files.count == 1 ? first.fileName : "\(first.fileName) + \(store.files.count - 1) more"
    }

    private var detail: String {
        store.files.count == 1 ? store.totalSizeFormatted : "\(store.files.count) files · \(store.totalSizeFormatted)"
    }

    var body: some View {
        HStack(spacing: 10) {
            ThumbnailStack(urls: store.files.prefix(2).map(\.url))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.brandBodyStrong)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(detail)
                    .font(.brandCaption)
                    .foregroundColor(Brand.inkSoft)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button("Change…") { store.pickFilesFromDialog() }
                .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: 26))
            Button { store.clearFiles() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Brand.fillStrong))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .foregroundColor(Brand.inkSoft)
            .help("Remove files")
            .accessibilityLabel("Remove files")
        }
        .padding(.leading, 12)
        .padding(.trailing, 10)
        .frame(height: 60)
        .groupSurface(cornerRadius: Brand.Radius.group, tint: isDropTargeted ? Brand.incoming : nil)
    }
}

/// Up to two real Quick Look thumbnails, the back one tilted.
struct ThumbnailStack: View {
    let urls: [URL]
    @State private var images: [URL: NSImage] = [:]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(urls.enumerated().reversed()), id: \.element) { index, url in
                Image(nsImage: images[url] ?? NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white, lineWidth: 2).padding(-2))
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 2)
                    .rotationEffect(.degrees(urls.count > 1 && index == 0 ? -6 : 0))
                    .offset(x: urls.count > 1 && index == 1 ? 16 : 2, y: urls.count > 1 && index == 0 ? 6 : 2)
            }
        }
        .frame(width: urls.count > 1 ? 52 : 38, height: 40, alignment: .topLeading)
        .task(id: urls) { await load() }
        .accessibilityHidden(true)
    }

    private func load() async {
        for url in urls where images[url] == nil {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 64, height: 64),
                                                       scale: NSScreen.main?.backingScaleFactor ?? 2,
                                                       representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                images[url] = rep.nsImage
            }
        }
    }
}

// MARK: - Device row

/// Another device on the Wi-Fi: click to send to it; Save keeps it for the menu bar.
private struct DeviceRowView: View {
    let device: LocalSendDevice
    let disabled: Bool
    /// nil when the device can't be saved (no encryption).
    var isSaved: Bool? = nil
    var onSave: () -> Void = {}
    var onMakeMyPhone: () -> Void = {}
    var onForget: () -> Void = {}
    let onTap: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            mainButton
            if let isSaved {
                if isSaved {
                    Label("Saved", systemImage: "checkmark")
                        .labelStyle(SavedLabelStyle())
                        .accessibilityLabel("\(device.alias) is saved")
                } else {
                    Button("Save", action: onSave)
                        .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: 26))
                        .help("Save to send to it from the menu bar and shortcuts")
                        .accessibilityLabel("Save \(device.alias)")
                }
                Menu {
                    Button("Make This My Phone", action: onMakeMyPhone)
                    if isSaved {
                        Divider()
                        Button("Forget…", role: .destructive, action: onForget)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(Brand.inkSoft)
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More for \(device.alias)")
                .accessibilityLabel("More for \(device.alias)")
            }
        }
        .frame(height: 52)
    }

    private var mainButton: some View {
        Button(action: onTap) {
            HStack(spacing: 10) {
                Image(systemName: device.systemIconName)
                    .font(.system(size: 14))
                    .foregroundColor(Brand.accent)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.alias)
                        .font(.brandBodyStrong)
                        .foregroundColor(Brand.ink)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        StatusShape(kind: .ready)
                        Text(isHovered && !disabled ? "Send to it" : "On this Wi-Fi")
                            .font(.brandCaption)
                            .foregroundColor(Brand.inkSoft)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(disabled ? "Choose files first" : "Send to \(device.alias)")
        .onHover { isHovered = $0 }
    }
}

/// "Saved": drawn like a small neutral capsule, but it's a label, not a button.
struct SavedLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 11, weight: .bold))
            configuration.title
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(Brand.ink)
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(Capsule().fill(Brand.fillStrong))
        .overlay(Capsule().strokeBorder(Brand.edge, lineWidth: 1))
    }
}
