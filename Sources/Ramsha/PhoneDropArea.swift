import SwiftUI
import AppKit

// MARK: - My Phone

/// Who you're sending to as plain text, then one dashed area that takes the files
/// (and then shows them), then Send.
struct PhoneDropArea: View {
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
