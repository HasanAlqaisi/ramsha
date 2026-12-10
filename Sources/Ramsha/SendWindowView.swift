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
private struct FileRow: View {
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

// MARK: - My Phone

/// Who you're sending to as plain text, then one dashed area that takes the files
/// (and then shows them), then Send.
private struct PhoneDropArea: View {
    @ObservedObject var store: RamshaStore
    @ObservedObject var discovery: NetworkDiscovery
    var isDropTargeted = false
    /// Show "Looking…" for the first few seconds before calling the phone missing.
    @State private var isSearching = true

    private var targets: [SavedPhone] { store.targetDevices }
    private var isAll: Bool { store.sendTarget == .all }
    private func onlineDevice(_ saved: SavedPhone) -> LocalSendDevice? {
        discovery.devices.first { $0.protocolScheme == "https" && $0.fingerprint.uppercased() == saved.fingerprint }
    }
    private var readyCount: Int { targets.filter { onlineDevice($0) != nil }.count }
    private var name: String {
        if isAll { return "All \(targets.count) devices" }
        guard let saved = targets.first else { return "My Phone" }
        return onlineDevice(saved)?.alias ?? saved.displayName
    }
    private var targetNames: String {
        let names = targets.map { onlineDevice($0)?.alias ?? $0.displayName }
        guard names.count > 1 else { return names.first ?? name }
        return names.dropLast().joined(separator: ", ") + " and " + names.last!
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                if store.savedDevices.count > 1 {
                    targetMenu
                } else {
                    nameText
                }
                statusLine
            }
            .padding(.bottom, 4)

            if store.files.isEmpty {
                dropArea
            } else {
                FileRow(store: store, isDropTargeted: isDropTargeted)
                Button {
                    store.sendToMyPhone()
                } label: {
                    Text(isAll ? "Send to All \(targets.count)" : "Send to \(name)")
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, height: RamshaMetrics.buttonLarge, fullWidth: true, returnHint: true))
                .keyboardShortcut(.defaultAction)
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: isDropTargeted)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: store.files.isEmpty)
        .task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            isSearching = false
        }
    }

    // MARK: Drop area

    private var dropArea: some View {
        let shape = RoundedRectangle(cornerRadius: RamshaMetrics.dropAreaRadius, style: .continuous)
        return Button { store.pickFilesFromDialog() } label: {
            VStack(spacing: 4) {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 24, weight: .regular))
                    .foregroundColor(Brand.accent)
                    .frame(height: 30)
                    .padding(.bottom, 8)
                Text(isDropTargeted ? "Let go to add" : "Drop files here")
                    .font(.brandHeadline)
                    .foregroundColor(Brand.ink)
                Text(isDropTargeted ? targetNames : "or click to choose")
                    .font(.system(size: 13))
                    .foregroundColor(Brand.inkSoft)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 200)
            .background(shape.fill(isDropTargeted ? Brand.incoming.opacity(0.12) : Color.clear))
            .overlay(
                Group {
                    if isDropTargeted {
                        shape.strokeBorder(Brand.incoming.opacity(0.75), lineWidth: 2)
                    } else {
                        shape.strokeBorder(Brand.incoming.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                    }
                }
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Choose files to send to \(name)")
        .accessibilityHint("Or drop files on this window")
    }

    // MARK: Who

    private var nameText: some View {
        Text(name)
            .font(.system(size: 22, weight: .bold))
            .tracking(-0.2)
            .foregroundColor(Brand.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    /// The name doubles as a menu to pick where sends go. My Phone itself doesn't change.
    private var targetMenu: some View {
        Menu {
            ForEach(store.savedDevices, id: \.fingerprint) { saved in
                let isMine = saved.fingerprint == store.savedPhone?.fingerprint
                Toggle(isOn: Binding(
                    get: { !isAll && targets.first?.fingerprint == saved.fingerprint },
                    set: { _ in SendTarget.set(isMine ? .myPhone : .device(saved.fingerprint)) }
                )) {
                    Text(isMine ? "\(saved.displayName) (My Phone)" : saved.displayName)
                }
            }
            Divider()
            Toggle(isOn: Binding(get: { isAll }, set: { _ in SendTarget.set(.all) })) {
                Text("All \(store.savedDevices.count) devices at once")
            }
        } label: {
            HStack(spacing: 4) {
                nameText
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Brand.inkSoft)
            }
            .contentShape(Rectangle())
        }
        .modifier(PlainMenuStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Choose where to send")
        .accessibilityLabel("Sending to \(name). Choose where to send")
    }

    private var statusLine: some View {
        HStack(spacing: 7) {
            if readyCount == 0 && isSearching {
                StatusShape(kind: .looking)
                Text("Looking for \(isAll ? "them" : "it")…")
            } else if isAll {
                StatusShape(kind: readyCount > 0 ? .ready : .away)
                Text("\(readyCount) of \(targets.count) ready on Wi-Fi")
            } else if readyCount > 0 {
                StatusShape(kind: .ready)
                Text("Ready on Wi-Fi")
            } else {
                StatusShape(kind: .away)
                Text("Not found yet. Open LocalSend on it")
            }
        }
        .lineLimit(1)
        .font(.system(size: 13, weight: .medium))
        .foregroundColor(Brand.inkSoft)
        .frame(height: 18)
    }
}

/// Keeps a menu's custom label as drawn (the borderless style can restyle it as a system control).
private struct PlainMenuStyle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 14.0, *) {
            content.menuStyle(.button).buttonStyle(.plain)
        } else {
            content.menuStyle(.borderlessButton)
        }
    }
}

// MARK: - First setup

/// First run: find the phone, then pick which one it is.
private struct OnboardingView: View {
    @ObservedObject var store: RamshaStore
    @ObservedObject var discovery: NetworkDiscovery
    var onTypeIP: () -> Void
    /// "Get it free" shows a code the phone can scan to download LocalSend.
    @State private var showGetLocalSend = false

    private var encrypted: [LocalSendDevice] {
        discovery.devices.filter { $0.protocolScheme == "https" }.sorted { rank($0) < rank($1) }
    }

    private func rank(_ device: LocalSendDevice) -> Int {
        ["mobile", "tablet"].contains(device.deviceType?.lowercased() ?? "") ? 0 : 1
    }

    var body: some View {
        VStack(spacing: 18) {
            if encrypted.isEmpty {
                RadarRings(symbol: "smartphone")
                    .accessibilityLabel("Looking for your phone")
                StateHeading(title: "Let's find your phone",
                             detail: "Open LocalSend on your phone, on the same Wi-Fi as this Mac.")
                encryptionStep
                if showGetLocalSend { getLocalSendHelp }
                VStack(alignment: .leading, spacing: 6) {
                    helpLink(symbol: "arrow.down.circle", text: "No LocalSend on your phone?", link: "Get it free") {
                        withAnimation(.easeOut(duration: 0.2)) { showGetLocalSend.toggle() }
                    }
                    if !store.isPhoneShortcut {
                        helpLink(symbol: "qrcode", text: nil, link: "Scan a QR code instead") {
                            store.showPairing = true
                        }
                    }
                    helpLink(symbol: "wifi", text: "Can't see your phone?", link: "Type its IP address", action: onTypeIP)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                StateHeading(title: "Which one is your phone?",
                             detail: "We'll remember it, so sending takes one click or one shortcut.")
                VStack(spacing: 8) {
                    ForEach(Array(encrypted.prefix(4).enumerated()), id: \.element.id) { index, device in
                        candidateRow(device, isFirst: index == 0)
                    }
                }
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Still looking for more…")
                        .font(.brandDetail)
                        .foregroundColor(Brand.inkSoft)
                }
                .frame(height: 20)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.25), value: discovery.devices.count)
    }

    /// Step 1, always shown: without Encryption the phone can't be recognized.
    private var encryptionStep: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("1")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(Brand.onPlum)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Brand.incoming))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Turn on Encryption")
                    .font(.brandBodyStrong)
                Text("In LocalSend on your phone: Settings → Encryption. It lets Ramsha recognize your phone.")
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .groupSurface()
        .accessibilityElement(children: .combine)
    }

    /// Phones scan this to open LocalSend's download page (App Store or Google Play).
    private var getLocalSendHelp: some View {
        HStack(spacing: 12) {
            if let qr = PairingSession.qrImage(for: "https://localsend.org/download") {
                Image(nsImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .padding(5)
                    .background(RoundedRectangle(cornerRadius: Brand.Radius.row, style: .continuous).fill(Color.white))
                    .accessibilityLabel("QR code to download LocalSend")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("It's free. Scan this with your phone's camera to get it, then open it.")
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Link("localsend.org/download", destination: URL(string: "https://localsend.org/download")!)
                    .font(.brandDetailStrong)
                    .foregroundColor(Brand.coralText)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .groupSurface()
        .transition(.opacity)
    }

    private func helpLink(symbol: String, text: String?, link: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .frame(width: 15)
            if let text {
                Text(text).font(.brandDetail).foregroundColor(Brand.inkSoft)
            }
            Button(link, action: action)
                .buttonStyle(.plain)
                .font(.brandDetailStrong)
                .foregroundColor(Brand.coralText)
        }
        .frame(height: 22)
    }

    private func candidateRow(_ device: LocalSendDevice, isFirst: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: device.systemIconName)
                .font(.system(size: 14))
                .foregroundColor(Brand.accent)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Brand.fillStrong))
            VStack(alignment: .leading, spacing: 2) {
                Text(device.alias)
                    .font(.brandBodyStrong)
                    .lineLimit(1)
                Text(device.subtitle)
                    .font(.brandCaption)
                    .foregroundColor(Brand.inkSoft)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if store.enrollingFingerprint == device.fingerprint {
                ProgressView().controlSize(.small)
            } else {
                Button(store.isPhoneShortcut ? "Send Here" : "This Is My Phone") {
                    if store.isPhoneShortcut { store.selectDevice(device) } else { store.makeMyPhone(device) }
                }
                .buttonStyle(CapsuleButtonStyle(kind: isFirst ? .primary : .secondary, height: RamshaMetrics.buttonSmall))
                .disabled(store.enrollingFingerprint != nil || (store.isPhoneShortcut && store.files.isEmpty))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .groupSurface()
    }
}

/// Three plum rings around an icon. They pulse outward while looking; still under Reduce Motion.
private struct RadarRings: View {
    let symbol: String
    @State private var animate = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                let size: CGFloat = [56, 88, 120][i]
                let base: Double = [0.5, 0.32, 0.18][i]
                Circle()
                    .strokeBorder(Brand.incoming.opacity(base), lineWidth: 1.5)
                    .frame(width: size, height: size)
                    .opacity(reduceMotion ? 1 : (animate ? 0.35 : 1))
                    .animation(reduceMotion ? nil :
                        .easeInOut(duration: 1.2).repeatForever(autoreverses: true).delay(Double(i) * 0.3),
                               value: animate)
            }
            Image(systemName: symbol)
                .font(.system(size: 20))
                .foregroundColor(Brand.accent)
        }
        .frame(width: 120, height: 120)
        .onAppear { animate = true }
    }
}

// MARK: - Add a device

/// Sheet: the devices on this Wi-Fi that aren't saved yet, each with Save. QR code and IP address as fallbacks.
struct AddDeviceSheet: View {
    @ObservedObject var store: RamshaStore
    @ObservedObject var discovery: NetworkDiscovery
    var onPairWithQR: () -> Void
    var onClose: () -> Void
    @State private var showManualIP = false
    /// Saved while this sheet was open: they stay listed with a check instead of vanishing.
    @State private var savedHere: Set<String> = []

    private var candidates: [LocalSendDevice] {
        discovery.devices.filter {
            $0.protocolScheme == "https" && (!store.isSaved($0) || savedHere.contains($0.fingerprint.uppercased()))
        }
    }
    /// Found, but can't be saved until Encryption is on.
    private var unencrypted: [LocalSendDevice] {
        discovery.devices.filter { $0.protocolScheme != "https" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Add a device")
                .font(.system(size: 17, weight: .bold))
            Text("Open LocalSend on the device, on the same Wi-Fi as this Mac. It shows up here.")
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            VStack(spacing: 8) {
                ForEach(candidates) { device in candidateRow(device) }
                ForEach(unencrypted) { device in unencryptedRow(device) }
                if candidates.isEmpty && unencrypted.isEmpty { lookingRow }
            }
            .padding(.top, 14)
            .animation(.easeOut(duration: 0.2), value: discovery.devices.count)

            if let error = store.enrollError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.brandDetail)
                    .foregroundColor(Brand.failed)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
            }

            VStack(alignment: .leading, spacing: 6) {
                link(symbol: "qrcode", text: "Not showing up?", link: "Scan a QR code instead", action: onPairWithQR)
                link(symbol: "wifi", text: nil, link: "Type its IP address") {
                    withAnimation(.easeOut(duration: 0.2)) { showManualIP.toggle() }
                }
                if showManualIP { manualIPField }
            }
            .padding(.top, 14)

            HStack {
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(width: RamshaMetrics.addDeviceSheetWidth)
        .sheetSurface()
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .onAppear {
            store.enrollError = nil
            discovery.refresh()
        }
    }

    private func candidateRow(_ device: LocalSendDevice) -> some View {
        let fingerprint = device.fingerprint.uppercased()
        return deviceRow(device, detail: device.subtitle) {
            if store.enrollingFingerprint == device.fingerprint {
                ProgressView().controlSize(.small)
            } else if store.isSaved(device) {
                Label("Saved", systemImage: "checkmark")
                    .labelStyle(SavedLabelStyle())
                    .accessibilityLabel("\(device.alias) is saved")
            } else {
                Button("Save") {
                    savedHere.insert(fingerprint)
                    store.addSavedDevice(device)
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, height: RamshaMetrics.buttonSmall))
                .disabled(store.enrollingFingerprint != nil)
                .help("Save to send to it from the menu bar and shortcuts")
                .accessibilityLabel("Save \(device.alias)")
            }
        }
    }

    private func unencryptedRow(_ device: LocalSendDevice) -> some View {
        deviceRow(device, detail: "Turn on Encryption in LocalSend → Settings to save it") { EmptyView() }
            .opacity(0.75)
    }

    private func deviceRow<Trailing: View>(_ device: LocalSendDevice, detail: String,
                                           @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 10) {
            Image(systemName: device.systemIconName)
                .font(.system(size: 14))
                .foregroundColor(Brand.accent)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Brand.fillStrong))
            VStack(alignment: .leading, spacing: 2) {
                Text(device.alias)
                    .font(.brandBodyStrong)
                    .lineLimit(1)
                Text(detail)
                    .font(.brandCaption)
                    .foregroundColor(Brand.inkSoft)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 56)
        .groupSurface()
    }

    private var lookingRow: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small).frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text("Looking for devices…")
                    .font(.brandBodyStrong)
                Text("Keep LocalSend open on the device.")
                    .font(.brandCaption)
                    .foregroundColor(Brand.inkSoft)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 56)
        .groupSurface()
    }

    private var manualIPField: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("For example 192.168.1.42", text: $store.manualIP)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { store.addManualIP() }
                Button(store.isProbingManualIP ? "Checking…" : "Find") { store.addManualIP() }
                    .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                    .disabled(store.isProbingManualIP || store.manualIP.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let err = store.manualIPError {
                Text(err).font(.brandDetail).foregroundColor(Brand.failed)
            }
        }
        .padding(.top, 4)
        .transition(.opacity)
    }

    private func link(symbol: String, text: String?, link: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .frame(width: 15)
            if let text {
                Text(text).font(.brandDetail).foregroundColor(Brand.inkSoft)
            }
            Button(link, action: action)
                .buttonStyle(.plain)
                .font(.brandDetailStrong)
                .foregroundColor(Brand.coralText)
        }
        .frame(height: 22)
    }
}

/// A state's title and one or two lines under it, centred.
private struct StateHeading: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .tracking(-0.2)
                .multilineTextAlignment(.center)
            Text(detail)
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Transfer states

private struct TransferStateView: View {
    @ObservedObject var store: RamshaStore

    var body: some View {
        VStack(spacing: 18) {
            content
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private var targetName: String {
        (store.target ?? store.savedPhone)?.displayName ?? "your phone"
    }

    @ViewBuilder
    private var content: some View {
        switch store.transferState {
        case .idle:
            EmptyView()

        case .preparing:
            PreparingFiles().frame(height: 120)
            StateHeading(title: "Getting files ready…", detail: "Zipping folders and shrinking big photos and videos.")
            buttons { cancelButton }

        case .findingPhone:
            RadarRings(symbol: "smartphone").frame(height: 120)
            StateHeading(title: "Finding \(targetName)", detail: "Make sure LocalSend is open on your phone.")
            buttons { cancelButton }

        case .waitingForAcceptance(let deviceName):
            AcceptPhone().frame(height: 120)
            StateHeading(title: "Waiting for \(deviceName)",
                         detail: "Tap Accept on your phone. To skip this, turn on Quick Save in LocalSend.")
            buttons { cancelButton }

        case .pinRequired(let device):
            StatusBadge(symbol: "lock", glow: Brand.incoming, size: 88, glyph: Brand.accent).frame(height: 120)
            StateHeading(title: "Enter the PIN", detail: "Type the PIN set in LocalSend on that device.")
            PINBoxes(pin: $store.pinInput) { store.submitPIN(for: device) }
            buttons {
                cancelButton
                Button("Send") { store.submitPIN(for: device) }
                    .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(store.pinInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }

        case .uploading(let deviceName, let current, let total, let fileName, let progress):
            let fraction = total > 0 ? min(max((Double(current - 1) + progress) / Double(total), 0), 1) : progress
            SendingRing(value: fraction).frame(height: 120)
            StateHeading(title: "Sending to \(deviceName)", detail: total > 1 ? "\(total) files" : fileName)
            VStack(spacing: 8) {
                GlowProgressBar(value: fraction)
                HStack {
                    Text(sentAmount(fraction))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.inkSoft)
                    Spacer()
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sending, \(Int((fraction * 100).rounded())) percent")
            buttons { cancelButton }

        case .completed(let deviceName, let fileCount):
            DeliveredBadge().frame(height: 120)
            StateHeading(title: "Sent to \(deviceName)!",
                         detail: fileCount == 1 ? "Your file arrived. Check your phone." : "All \(fileCount) files arrived. Check your phone.")
            buttons {
                if !store.isPhoneShortcut {
                    Button("Send More") { store.clearFiles() }
                        .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                }
                Button("Done") {
                    if let onDone = store.onDone { onDone() } else { NSApp.keyWindow?.performClose(nil) }
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                .keyboardShortcut(.defaultAction)
            }

        case .queued(let deviceName):
            StatusBadge(symbol: "hourglass", glow: Brand.waiting, size: 88).frame(height: 120)
            StateHeading(title: "Will send when \(deviceName) is back",
                         detail: "It waits in the menu bar and goes by itself when LocalSend opens on your phone.")
            buttons {
                Button("Done") {
                    if let onDone = store.onDone { onDone() } else { store.clearFiles() }
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                .keyboardShortcut(.defaultAction)
            }

        case .failed(let message):
            StatusBadge(symbol: "xmark", glow: Brand.failed, size: 88).frame(height: 120)
            StateHeading(title: "Couldn't send", detail: "Check these two things, then try again.")
                .help(message)
            VStack(spacing: 6) {
                checkRow("LocalSend is open on your phone")
                checkRow("Your phone and Mac are on the same Wi-Fi")
            }
            buttons {
                Button(store.isPhoneShortcut && store.savedPhone == nil ? "Choose Phone" : "Cancel") {
                    store.transferState = .idle
                }
                .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                .keyboardShortcut(.cancelAction)
                Button("Try Again") { store.retry() }
                    .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(store.files.isEmpty)
            }
        }
    }

    /// "7.7 of 12.4 MB": the share of the chosen files already sent.
    private func sentAmount(_ fraction: Double) -> String {
        let total = store.files.reduce(Int64(0)) { $0 + $1.size }
        guard total > 0 else { return "" }
        let sent = Int64(Double(total) * fraction)
        return "\(ByteCountFormatter.string(fromByteCount: sent, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
    }

    private func checkRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Brand.inkSoft)
                .frame(width: 16)
            Text(text).font(.brandBody)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.fill))
    }

    private func buttons<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) { content() }
    }

    private var cancelButton: some View {
        Button("Cancel") { store.cancelTransfer() }
            .buttonStyle(CapsuleButtonStyle(kind: .secondary))
            .keyboardShortcut(.cancelAction)
    }
}

/// Three file cards, fanned: folders being zipped, photos being shrunk.
private struct PreparingFiles: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            card("folder").rotationEffect(.degrees(-12)).offset(x: 22, y: 36)
            card("photo").rotationEffect(.degrees(8)).offset(x: 52, y: 30)
            card("doc").rotationEffect(.degrees(-2)).offset(x: 37, y: 22)
        }
        .frame(width: 120, height: 120, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func card(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16))
            .foregroundColor(Brand.accent)
            .frame(width: 46, height: 58)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(light: 0xFBF1EB, dark: 0x3A2430)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Brand.edge))
            .shadow(color: .black.opacity(0.15), radius: 5, y: 4)
    }
}

/// A phone outline with LocalSend's green Accept button.
private struct AcceptPhone: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Brand.ink, lineWidth: 3)
            .frame(width: 64, height: 112)
            .overlay(alignment: .bottom) {
                Text("Accept")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Brand.onWaiting)
                    .padding(.horizontal, 8)
                    .frame(height: 18)
                    .background(Capsule().fill(Brand.success))
                    .padding(.bottom, 16)
            }
            .accessibilityHidden(true)
    }
}

/// The app icon inside a coral ring that fills as the files go.
private struct SendingRing: View {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Brand.fillStrong, lineWidth: 6)
            Circle()
                .trim(from: 0, to: max(0.02, value))
                .stroke(Brand.brandLead, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: value)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 68, height: 68)
        }
        .frame(width: 104, height: 104)
        .frame(width: 120, height: 120)
        .accessibilityHidden(true)
    }
}

/// The PIN as boxes, one digit each. Typing goes to a hidden field.
private struct PINBoxes: View {
    @Binding var pin: String
    var onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let chars = Array(pin)
        let count = max(6, chars.count)
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Text(i < chars.count ? String(chars[i]) : "")
                    .font(.system(size: 22, weight: .bold))
                    .frame(width: 40, height: 48)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.fill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(focused && i == min(chars.count, count - 1) ? Brand.incoming : Brand.edge, lineWidth: 1.5))
            }
        }
        .background(
            TextField("PIN", text: $pin)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(onSubmit)
                .opacity(0.01)
                .accessibilityLabel("PIN")
        )
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear { focused = true }
    }
}

/// The joy moment: a green check pops in and confetti bursts out.
private struct DeliveredBadge: View {
    @State private var popped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ConfettiBurst()
            StatusBadge(symbol: "checkmark", glow: Brand.success, size: 88)
                .scaleEffect(popped || reduceMotion ? 1 : 0.4)
                .opacity(popped || reduceMotion ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { popped = true }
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
private struct SavedLabelStyle: LabelStyle {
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
