import SwiftUI
import AppKit

// MARK: - First setup

/// First run: find the phone, then pick which one it is.
struct OnboardingView: View {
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
struct RadarRings: View {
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

/// A state's title and one or two lines under it, centred.
struct StateHeading: View {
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
