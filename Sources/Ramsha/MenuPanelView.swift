import SwiftUI
import AppKit

/// The panel that opens from the menu bar icon. The ink card is the phone; everything under it is a plain menu.
struct MenuPanelView: View {
    @ObservedObject var app: AppDelegate
    @ObservedObject var store: RamshaStore
    @ObservedObject var discovery: NetworkDiscovery
    @ObservedObject var queue: SendQueue
    @ObservedObject var receiver: ReceiveCoordinator
    @ObservedObject private var clipboardShortcut = HotKeyShortcut.clipboard
    @ObservedObject private var tabShortcut = HotKeyShortcut.browserTab
    @ObservedObject private var recents = RecentSends.shared
    @ObservedObject private var received = ReceivedFiles.shared
    @StateObject private var localSendOnMac = LocalSendOnMac()
    /// True when macOS already draws glass behind the panel (we switch it to clear).
    @State private var systemGlass = false
    /// The device list under the card, when there is more than one device.
    @AppStorage("panelDevicesExpanded") private var devicesExpanded = true

    private var hasPhone: Bool { store.savedPhone != nil }
    private var severalDevices: Bool { store.savedDevices.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            phoneHeader
            if hasPhone {
                if severalDevices {
                    if devicesExpanded { deviceList }
                } else if readyCount > 0 && uploadProgress == nil && !localSendOnMac.isRunning {
                    // As in the comps: offered only when everything is calm. While sending, while
                    // the phone is away or with the LocalSend warning up, the panel leaves it out.
                    addDeviceRow
                }
            }
            PanelSeparator()
            VStack(spacing: 0) {
                PanelRow(title: "Send Clipboard", symbol: "list.clipboard",
                         keys: clipboardShortcut.isActive ? clipboardShortcut.combo.symbols : nil) {
                    closePanel(); app.sendClipboard()
                }
                PanelRow(title: "Send Browser Tab", symbol: "safari",
                         keys: tabShortcut.isActive ? tabShortcut.combo.symbols : nil) {
                    closePanel(); app.sendBrowserTab()
                }
                PanelRow(title: "Choose Files to Send…", symbol: "folder") {
                    closePanel(); app.chooseFilesAndSend()
                }
            }
            .disabled(!hasPhone)
            if localSendOnMac.isRunning {
                PanelSeparator()
                localSendWarning
            }
            if !queue.items.isEmpty {
                PanelSeparator()
                waitingList
            }
            if hasPhone && !history.isEmpty {
                PanelSeparator()
                activityList
            }
            PanelSeparator()
            VStack(spacing: 0) {
                PanelRow(title: "Open Ramsha", symbol: "macwindow") {
                    closePanel(); app.showMainWindow()
                }
                PanelRow(title: "Settings…", symbol: "gearshape", keys: ["⌘", ","]) {
                    closePanel(); app.showSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
                PanelRow(title: "Quit Ramsha", symbol: "power", keys: ["⌘", "Q"]) { NSApp.terminate(nil) }
                    .keyboardShortcut("q", modifiers: .command)
            }
        }
        .padding(8)
        .frame(width: RamshaMetrics.menuBarPanelWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(WindowGlassBackground(cornerRadius: Brand.Radius.card, drawsGlass: !systemGlass))
        .background(ClearWindowBackground { found in if systemGlass != found { systemGlass = found } })
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .onAppear {
            discovery.refresh()
            recents.reload()
        }
    }

    // MARK: The ink card

    /// Where the next send goes, and whether it can go now. While a send runs, its progress.
    private var phoneHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(cardEyebrow)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Brand.onCardSoft)
                    Text(cardTitle)
                        .font(.brandTitle3)
                        .foregroundColor(Brand.onCard)
                        .lineLimit(1)
                    if hasPhone && uploadProgress == nil {
                        HStack(spacing: 6) {
                            StatusShape(kind: readyCount > 0 ? .ready : .away, onCard: true)
                            Text(statusLine).lineLimit(1)
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.onCard)
                    }
                }
                Spacer(minLength: 0)
                cardIcon
            }
            if let upload = uploadProgress {
                VStack(spacing: 6) {
                    GlowProgressBar(value: upload.fraction, fill: AnyShapeStyle(Color(hex: 0xFF8760)),
                                    track: Brand.onCard.opacity(0.16))
                    HStack {
                        Text(upload.total > 1 ? "\(upload.index) of \(upload.total) files" : upload.file)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Brand.onCardSoft)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text("\(Int((upload.fraction * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundColor(Brand.onCard)
                    }
                }
                .padding(.top, 10)
                .accessibilityElement(children: .combine)
            }
            if !hasPhone {
                Button("Set Up My Phone…") { closePanel(); app.showMainWindow() }
                    .buttonStyle(OnCardButtonStyle())
                    .padding(.top, 10)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 78)
        .brandCard(cornerRadius: Brand.Radius.group)
    }

    @ViewBuilder
    private var cardIcon: some View {
        let circle = Circle().fill(Brand.inkFill)
        let ring = Circle().strokeBorder(Brand.onCard.opacity(0.18), lineWidth: 1)
        if hasPhone && severalDevices && uploadProgress == nil {
            Button { devicesExpanded.toggle() } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .semibold))
                    .rotationEffect(.degrees(devicesExpanded ? 180 : 0))
                    .foregroundColor(Brand.onCard)
                    .frame(width: 40, height: 40)
                    .background(circle)
                    .overlay(ring)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(devicesExpanded ? "Hide devices" : "Choose where to send")
            .accessibilityLabel(devicesExpanded ? "Hide devices" : "Show devices")
        } else {
            Image(systemName: "smartphone")
                .font(.system(size: 18, weight: .regular))
                .foregroundColor(Brand.onCard)
                .frame(width: 40, height: 40)
                .background(circle)
                .overlay(ring)
                .accessibilityHidden(true)
        }
    }

    private var cardEyebrow: String {
        if !hasPhone || (store.sendTarget == .myPhone && uploadProgress == nil) { return "My Phone" }
        return "Sending to"
    }

    private var cardTitle: String {
        guard hasPhone else { return "No phone yet" }
        if case .uploading(let device, _, _, _, _) = store.transferState { return device }
        return store.sendTarget == .all ? "All \(store.targetDevices.count) devices" : targetName
    }

    private var readyCount: Int { store.targetDevices.filter { isOnline($0.fingerprint) }.count }

    private var statusLine: String {
        if store.sendTarget == .all { return "\(readyCount) of \(store.targetDevices.count) ready on Wi-Fi" }
        return readyCount > 0 ? "Ready on Wi-Fi" : "Away. Open LocalSend on it"
    }

    private struct Upload { let index: Int, total: Int, file: String, fraction: Double }

    /// The send in progress, across all its files.
    private var uploadProgress: Upload? {
        guard case .uploading(_, let index, let total, let file, let progress) = store.transferState else { return nil }
        let fraction = total > 0 ? (Double(index - 1) + progress) / Double(total) : progress
        return Upload(index: index, total: total, file: file, fraction: min(max(fraction, 0), 1))
    }

    // MARK: Devices

    /// Where sends go. Picking a device here changes the send target only; My Phone stays the same.
    private var deviceList: some View {
        VStack(spacing: 0) {
            ForEach(store.savedDevices, id: \.fingerprint) { saved in
                let isMine = saved.fingerprint == store.savedPhone?.fingerprint
                let selected = store.sendTarget != .all && store.targetDevices.first?.fingerprint == saved.fingerprint
                let online = isOnline(saved.fingerprint)
                DeviceRow(selected: selected, title: saved.displayName, isMine: isMine,
                          status: online ? .ready : .away, detail: online ? "Ready on Wi-Fi" : "Away") {
                    SendTarget.set(isMine ? .myPhone : .device(saved.fingerprint))
                }
                .contextMenu {
                    if !isMine {
                        Button("Make This My Phone") { SavedPhone.makeDefault(saved.fingerprint) }
                    }
                    Button("Forget \(saved.displayName)…", role: .destructive) { confirmForget(saved) }
                }
                .accessibilityLabel("\(saved.displayName)\(isMine ? ", my phone" : ""), \(online ? "online" : "away")\(selected ? ", selected" : "")")
            }
            let total = store.savedDevices.count
            let ready = store.savedDevices.filter { isOnline($0.fingerprint) }.count
            DeviceRow(selected: store.sendTarget == .all, title: "All \(total) devices at once", isMine: false,
                      status: ready > 0 ? .ready : .away, detail: "\(ready) of \(total) ready on Wi-Fi") {
                SendTarget.set(.all)
            }
            .accessibilityLabel("All devices at once\(store.sendTarget == .all ? ", selected" : "")")
            addDeviceRow
        }
    }

    private var addDeviceRow: some View {
        PanelRow(title: "Add Another Device…", symbol: "plus", iconColor: Brand.inkSoft) {
            closePanel(); app.showMainWindow(); store.showAddDevice = true
        }
        .help("Find another device on this Wi-Fi and save it")
    }

    private func isOnline(_ fingerprint: String) -> Bool {
        discovery.devices.contains { $0.protocolScheme == "https" && $0.fingerprint.uppercased() == fingerprint }
    }

    // MARK: Boxes

    private var localSendWarning: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                    .font(.system(size: 14))
                    .foregroundColor(Brand.accent)
                Text("LocalSend is also open on this Mac")
                    .font(.brandDetailStrong)
            }
            Text("Your phone will see this Mac twice. Ramsha already receives for you, so you can quit LocalSend here.")
                .font(.brandDetail)
                .foregroundColor(Brand.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            Button("Quit LocalSend on This Mac") { localSendOnMac.quit() }
                .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: RamshaMetrics.buttonSmall))
                .padding(.top, 10)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .groupSurface(cornerRadius: 12)
        .padding(.horizontal, 2)
    }

    /// Every waiting send, each with its device and a way to cancel it. Pinned above the history.
    private var waitingList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "hourglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Brand.waiting)
                Text(waitingTitle).font(.brandBodyStrong).lineLimit(1)
            }
            .frame(height: 20)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(queue.items) { item in
                        HStack(spacing: 8) {
                            Image(systemName: "doc")
                                .font(.system(size: 12))
                                .foregroundColor(Brand.inkSoft)
                            Text(item.title)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            Text("To \(deviceName(item.deviceFingerprint))")
                                .font(.brandCaption)
                                .foregroundColor(Brand.inkSoft)
                                .lineLimit(1)
                            Button { queue.remove(item.id) } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9, weight: .bold))
                                    .frame(width: 22, height: 22)
                                    .background(Circle().fill(Brand.fillStrong))
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(Brand.inkSoft)
                            .help("Don't send")
                            .accessibilityLabel("Don't send \(item.title)")
                        }
                        .frame(height: 30)
                    }
                }
            }
            .frame(maxHeight: queue.items.count > 4 ? 120 : nil)
            .fixedSize(horizontal: false, vertical: queue.items.count <= 4)
            .padding(.top, 4)
            Text("They go by themselves when LocalSend opens on the device.")
                .font(.brandCaption)
                .foregroundColor(Brand.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .groupSurface(cornerRadius: 12, tint: Brand.waiting)
        .padding(.horizontal, 2)
    }

    // MARK: Activity

    /// Sent and received items in one list, newest first.
    private enum HistoryItem: Identifiable {
        case sent(RecentSends.Entry)
        case received(ReceivedFiles.Entry)

        var id: UUID {
            switch self {
            case .sent(let entry): return entry.id
            case .received(let entry): return entry.id
            }
        }
        var date: Date {
            switch self {
            case .sent(let entry): return entry.date
            case .received(let entry): return entry.date
            }
        }
    }

    private var history: [HistoryItem] {
        (recents.entries.map(HistoryItem.sent) + received.entries.map(HistoryItem.received))
            .sorted { $0.date > $1.date }
    }

    private var activityList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Activity")
                    .font(.brandEyebrow)
                    .tracking(0.2)
                    .foregroundColor(Brand.inkSoft)
                Spacer()
                Button("Clear") {
                    recents.clear()
                    received.clear()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Brand.inkSoft)
                .help("Clear sent and received history")
            }
            .frame(height: 26)
            .padding(.horizontal, 10)
            ForEach(history.prefix(5)) { item in
                historyRow(item)
            }
        }
    }

    @ViewBuilder
    private func historyRow(_ item: HistoryItem) -> some View {
        switch item {
        case .sent(let entry):
            let available = !entry.transferFiles.isEmpty
            ActivityRow(symbol: "arrow.up", color: Brand.inkSoft, title: entry.title,
                        detail: "To \(entry.deviceName) · \(entry.date.formatted(.relative(presentation: .named)))",
                        actionSymbol: "arrow.clockwise", actionHelp: "Send again",
                        unavailable: available ? nil : "File moved") {
                closePanel()
                app.sendAgain(entry)
            }
        case .received(let entry):
            ActivityRow(symbol: "arrow.down", color: Brand.accent, title: entry.title,
                        detail: "From \(entry.sender) · \(entry.date.formatted(.relative(presentation: .named)))",
                        actionSymbol: "magnifyingglass", actionHelp: "Show in Finder", unavailable: nil) {
                closePanel()
                received.showInFinder(entry)
            }
        }
    }

    // MARK: Helpers

    /// The single target's name, preferring the name it currently uses on the network.
    private var targetName: String {
        guard let saved = store.targetDevices.first else { return "My Phone" }
        return discovery.devices.first { $0.fingerprint.uppercased() == saved.fingerprint }?.alias ?? saved.displayName
    }

    private var waitingTitle: String {
        let names = Set(queue.items.map { deviceName($0.deviceFingerprint) })
        return names.count == 1 ? "Waiting for \(names.first!)" : "Waiting to send"
    }

    private func deviceName(_ fingerprint: String?) -> String {
        let fp = fingerprint ?? store.savedPhone?.fingerprint
        return store.savedDevices.first { $0.fingerprint == fp }?.displayName ?? "My Phone"
    }

    private func confirmForget(_ saved: SavedPhone) {
        let name = saved.displayName
        let fingerprint = saved.fingerprint
        closePanel()
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Forget \(name)?"
            alert.informativeText = "Ramsha will stop remembering \(name). You can save or pair it again anytime."
            let forget = alert.addButton(withTitle: "Forget")
            forget.hasDestructiveAction = true
            forget.keyEquivalent = ""
            let cancel = alert.addButton(withTitle: "Cancel")
            cancel.keyEquivalent = "\u{1b}"
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn {
                SavedPhone.remove(fingerprint)
            }
        }
    }

    private func closePanel() {
        NSApp.keyWindow?.close()
    }
}

/// A 1 pt rule between the panel's groups.
private struct PanelSeparator: View {
    var body: some View {
        Rectangle()
            .fill(Brand.separator)
            .frame(height: 1)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .accessibilityHidden(true)
    }
}

/// A menu row: 30 tall, a faint fill on hover.
private struct PanelRow: View {
    let title: String
    let symbol: String
    var keys: [String]? = nil
    var iconColor: Color = Brand.accent
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 13))
                    .frame(width: 16)
                    .foregroundColor(isEnabled ? iconColor : Brand.inkTertiary)
                Text(title)
                    .font(.brandBody)
                    .foregroundColor(isEnabled ? Brand.ink : Brand.inkTertiary)
                Spacer()
                if let keys {
                    Text(keys.joined())
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(isEnabled ? Brand.inkSoft : Brand.inkTertiary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: RamshaMetrics.menuRowHeight)
            .background(
                RoundedRectangle(cornerRadius: Brand.Radius.row, style: .continuous)
                    .fill(hovered && isEnabled ? Brand.fill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

/// A device under the card: a check when it's the target, its name, and whether it's ready.
private struct DeviceRow: View {
    let selected: Bool
    let title: String
    let isMine: Bool
    let status: StatusKind
    let detail: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Brand.accent)
                    .frame(width: 14)
                    .opacity(selected ? 1 : 0)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(title).font(.brandBodyStrong).lineLimit(1)
                        if isMine { TagBadge(text: "My Phone", color: Brand.accent) }
                    }
                    HStack(spacing: 5) {
                        StatusShape(kind: status)
                        Text(detail).font(.brandCaption).foregroundColor(Brand.inkSoft).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: Brand.Radius.row, style: .continuous)
                    .fill(selected || hovered ? Brand.fill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

/// One sent or received item; the whole row is the button, its action shown on hover.
private struct ActivityRow: View {
    let symbol: String
    let color: Color
    let title: String
    let detail: String
    let actionSymbol: String
    let actionHelp: String
    /// Why the action can't run (e.g. the file moved); nil when it can.
    let unavailable: String?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button { if unavailable == nil { action() } } label: {
            HStack(spacing: 10) {
                RowIcon(symbol: symbol, color: color, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.brandBodyStrong)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let unavailable { TagBadge(text: unavailable) }
                    }
                    Text(detail)
                        .font(.brandCaption)
                        .foregroundColor(Brand.inkSoft)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: actionSymbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Brand.inkSoft)
                    .opacity(hovered && unavailable == nil ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .frame(height: RamshaMetrics.activityRowHeight)
            .background(
                RoundedRectangle(cornerRadius: Brand.Radius.row, style: .continuous)
                    .fill(hovered && unavailable == nil ? Brand.fill : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(unavailable ?? actionHelp)
        .accessibilityLabel("\(title), \(detail)")
        .accessibilityHint(unavailable ?? actionHelp)
    }
}
