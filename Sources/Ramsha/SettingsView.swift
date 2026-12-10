import SwiftUI
import AppKit

/// Every setting in one window: devices, sending, receiving, shortcuts and general.
/// Replaces the checkboxes that used to expand inside the menu bar panel.
struct SettingsView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var store: RamshaStore
    @ObservedObject var discovery: NetworkDiscovery
    @ObservedObject var receiver: ReceiveCoordinator
    @ObservedObject var updates: Updates
    @AppStorage(MediaShrinker.preferenceKey) private var shrinkMedia = false
    @AppStorage(Settings.zipFoldersKey) private var zipFolders = true
    @AppStorage(Settings.autoAcceptKey) private var autoAccept = true
    @AppStorage(Settings.autoCopyKey) private var autoCopy = true
    @ObservedObject private var clipboardShortcut = HotKeyShortcut.clipboard
    @ObservedObject private var tabShortcut = HotKeyShortcut.browserTab
    @State private var showShortcutHelp = false
    @State private var pendingForget: SavedPhone?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Settings")
                    .font(.system(size: 26, weight: .bold))
                    .tracking(-0.26)

                section("Devices") {
                    if store.savedDevices.isEmpty {
                        row {
                            Text("No devices yet. Set up your phone to start sending.")
                                .font(.system(size: 13))
                                .foregroundColor(Brand.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Button("Set Up My Phone…") { app.showMainWindow() }
                                .buttonStyle(CapsuleButtonStyle(kind: .primary, height: RamshaMetrics.buttonSmall))
                        }
                    } else {
                        ForEach(Array(store.savedDevices.enumerated()), id: \.element.fingerprint) { index, saved in
                            if index > 0 { rowSeparator }
                            deviceRow(saved)
                        }
                        rowSeparator
                        row {
                            Button {
                                app.showMainWindow()
                                store.showAddDevice = true
                            } label: {
                                Label("Add a Device…", systemImage: "plus")
                            }
                            Button {
                                app.showMainWindow()
                                store.showPairing = true
                            } label: {
                                Label("Pair with QR Code…", systemImage: "qrcode")
                            }
                            Spacer(minLength: 0)
                        }
                        .labelStyle(CapsuleLabelStyle())
                        .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                    }
                }

                section("Sending") {
                    toggle("Make large photos & videos smaller",
                           detail: "Photos up to 2560 px, videos at 720p. Your originals stay as they are.",
                           isOn: $shrinkMedia)
                    rowSeparator
                    toggle("Send folders as one zip file",
                           detail: "Faster, and one Accept on the phone instead of one per file.",
                           isOn: $zipFolders)
                }

                section("Receiving") {
                    toggle("Receive files from my phone",
                           detail: "Files are saved to Downloads.",
                           isOn: $receiver.isEnabled)
                    rowSeparator
                    Group {
                        toggle("Auto-save files from my devices",
                               detail: "Skip the Accept prompt for devices you've saved.",
                               isOn: $autoAccept)
                        rowSeparator
                        toggle("Auto-copy text from my devices",
                               detail: "Text arrives straight on the clipboard.",
                               isOn: $autoCopy)
                    }
                    .disabled(!receiver.isEnabled)
                    .opacity(receiver.isEnabled ? 1 : 0.5)
                }

                section("Shortcuts") {
                    row {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Keyboard shortcuts")
                                .font(.brandBodyStrong)
                            Text("Send from Finder, your clipboard or your browser with one key.")
                                .font(.brandDetail)
                                .foregroundColor(Brand.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 6) {
                                ForEach(Array(shortcutKeys.enumerated()), id: \.offset) { _, keys in
                                    GlassKeyCaps(keys: keys)
                                }
                            }
                            .padding(.top, 6)
                        }
                        Spacer(minLength: 8)
                        Button("Change…") { showShortcutHelp = true }
                            .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                    }
                }

                section("General") {
                    toggle("Open at Login",
                           detail: "Ramsha waits in the menu bar so shortcuts always work.",
                           isOn: Binding(get: { app.opensAtLogin }, set: { app.setOpensAtLogin($0) }))
                    rowSeparator
                    row {
                        Button("Feature Tour…") { app.showTour() }
                        Button("Replay Welcome Animation") { WelcomeIntro.play() }
                        Spacer(minLength: 0)
                    }
                    .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                }

                section("Updates & Help") {
                    if updates.isAvailable {
                        toggle("Check for updates automatically",
                               detail: "Once a day. Updates install when you agree.",
                               isOn: Binding(get: { updates.automaticallyChecks }, set: { updates.automaticallyChecks = $0 }))
                        rowSeparator
                    }
                    row {
                        Text("Version \(Updates.versionString)")
                            .font(.brandDetail)
                            .foregroundColor(Brand.inkSoft)
                            .textSelection(.enabled)
                        Spacer(minLength: 8)
                        if updates.isAvailable {
                            Button("Check Now") { updates.checkForUpdates() }
                                .disabled(!updates.canCheck)
                        }
                        Button("Report a Problem…") { app.showReportProblem() }
                    }
                    .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                }

                Text("Ramsha works with LocalSend but isn't made by or affiliated with the LocalSend project.")
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 20)
        }
        // The title bar (28) sits above this, inside the window's 600.
        .frame(width: RamshaMetrics.settingsSize.width, height: RamshaMetrics.settingsSize.height - 28)
        .background(WindowGlassBackground(dense: true))
        .foregroundColor(Brand.ink)
        .tint(Brand.incoming)
        .sheet(isPresented: $showShortcutHelp) {
            ShortcutHelpView { showShortcutHelp = false }
        }
        .alert("Forget \(pendingForget?.displayName ?? "this device")?",
               isPresented: Binding(get: { pendingForget != nil }, set: { if !$0 { pendingForget = nil } }),
               presenting: pendingForget) { saved in
            Button("Forget", role: .destructive) { SavedPhone.remove(saved.fingerprint) }
            Button("Cancel", role: .cancel) {}
        } message: { saved in
            Text("Ramsha will stop remembering \(saved.displayName). You can save or pair it again anytime.")
        }
    }

    // MARK: Pieces

    /// The Finder, clipboard and browser tab shortcuts that are on.
    private var shortcutKeys: [[String]] {
        var all: [[String]] = []
        let finder = ShortcutStatus.current().keys
        if !finder.isEmpty { all.append(finder) }
        if clipboardShortcut.isActive { all.append(clipboardShortcut.combo.symbols) }
        if tabShortcut.isActive { all.append(tabShortcut.combo.symbols) }
        return all
    }

    private func deviceRow(_ saved: SavedPhone) -> some View {
        let isMine = saved.fingerprint == store.savedPhone?.fingerprint
        let online = discovery.devices.contains {
            $0.protocolScheme == "https" && $0.fingerprint.uppercased() == saved.fingerprint
        }
        return row {
            StatusShape(kind: online ? .ready : .away)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(saved.displayName)
                        .font(.brandBodyStrong)
                        .lineLimit(1)
                    if isMine { TagBadge(text: "My Phone", color: Brand.accent) }
                }
                Text(online ? "Ready on Wi-Fi" : "Away")
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                if !isMine {
                    Button("Make My Phone") { SavedPhone.makeDefault(saved.fingerprint) }
                }
                Button("Forget…") { pendingForget = saved }
            }
            .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: 26))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(saved.displayName)\(isMine ? ", my phone" : ""), \(online ? "online" : "away")")
    }

    private func toggle(_ title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.brandBodyStrong)
                Text(detail)
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(PlumSwitchStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    /// One row of a group: 12 by 14 padding, content centred.
    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 12) { content() }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 52)
    }

    private var rowSeparator: some View {
        Rectangle().fill(Brand.separator).frame(height: 1)
    }

    /// One group per topic: a faint fill with a hairline edge, rows split by 1 pt rules.
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Brand.inkSoft)
                .padding(.leading, 4)
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .groupSurface()
        }
    }
}

/// The switch: 38 by 22, plum when on.
struct PlumSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Button { configuration.isOn.toggle() } label: {
                Capsule()
                    .fill(configuration.isOn ? Brand.incoming : Brand.fillStrong)
                    .overlay(Capsule().strokeBorder(Brand.edge, lineWidth: 1))
                    .frame(width: 38, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle()
                            .fill(Color.white)
                            .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                            .frame(width: 18, height: 18)
                            .padding(2)
                    }
                    .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.8), value: configuration.isOn)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture { if isEnabled { configuration.isOn.toggle() } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? "on" : "off")
        .accessibilityAction { configuration.isOn.toggle() }
    }
}

/// A label inside a small capsule button: icon then title, 6 apart.
struct CapsuleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.font(.system(size: 12, weight: .semibold))
            configuration.title
        }
    }
}
