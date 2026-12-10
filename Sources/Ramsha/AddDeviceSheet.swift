import SwiftUI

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
