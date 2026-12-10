import AppKit
import SwiftUI
import Network
import CoreImage.CIFilterBuiltins

/// QR pairing: the phone's camera opens a one-time link served by this Mac. The request tells us
/// the phone's address; we find LocalSend there, check its certificate, and save it.
@MainActor
final class PairingSession: ObservableObject {
    enum Status: Equatable {
        case starting
        case waiting
        case checking
        case paired(String)
        case failed(String)
    }

    @Published private(set) var status: Status = .starting {
        didSet {
            if case .failed(let message) = status {
                Log.pairing.error("pairing failed: \(message, privacy: .public)")
            }
        }
    }
    @Published private(set) var link: String?
    private let store: RamshaStore
    private var listener: NWListener?
    private let token = (0..<12).map { _ in String("abcdefghjkmnpqrstuvwxyz23456789".randomElement()!) }.joined()
    private let queue = DispatchQueue(label: "app.tryramsha.ramsha.pairing")

    init(store: RamshaStore) { self.store = store }

    func start() {
        guard listener == nil else { return }
        guard let ip = Self.localIPv4() else {
            status = .failed("This Mac isn't on Wi-Fi or a network. Connect to the same Wi-Fi as your phone.")
            return
        }
        do {
            let listener = try NWListener(using: .tcp)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self else { return }
                    if case .ready = state, let port = self.listener?.port?.rawValue {
                        self.link = "http://\(ip):\(port)/p/\(self.token)"
                        if self.status == .starting { self.status = .waiting }
                    } else if case .failed = state {
                        self.status = .failed("Couldn't start pairing. Try again.")
                    }
                }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            status = .failed("Couldn't start pairing. Try again.")
        }
        // The link only works for 10 minutes.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000_000)
            self?.stop()
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: Requests from the phone

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            let request = String(decoding: data ?? Data(), as: UTF8.self)
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            var ip: String?
            if case .hostPort(let host, _) = connection.endpoint {
                let text = "\(host)"
                ip = (text.hasPrefix("::ffff:") ? String(text.dropFirst(7)) : text).split(separator: "%").first.map(String.init)
            }
            Task { @MainActor in
                guard let self else { connection.cancel(); return }
                guard path == "/p/\(self.token)", let ip else {
                    Self.respond(connection, status: "404 Not Found", html: Self.page(title: "Link expired",
                        body: "Scan the new code shown in Ramsha on your Mac."))
                    return
                }
                let html = await self.pair(ip: ip)
                Self.respond(connection, status: "200 OK", html: html)
            }
        }
    }

    private func pair(ip: String) async -> String {
        if case .paired(let name) = status {
            return Self.page(title: "Paired with \(Self.escape(name))", body: "You can close this page.", success: true)
        }
        status = .checking
        let discovery = store.discovery
        var device = discovery.devices.first { $0.ip == ip && $0.protocolScheme == "https" }
        if device == nil, case .success(let found) = await discovery.probeManualIP("\(ip):53317") {
            device = found
        }
        guard let device else {
            status = .failed("Your phone opened the link, but LocalSend isn't open on it. Open LocalSend, then tap Try again on the phone.")
            return Self.page(title: "Open LocalSend",
                body: "Open the LocalSend app on this phone, keep it on the same Wi-Fi as your Mac, then tap Try again.",
                action: ("Try again", "/p/\(token)"), showDownload: true)
        }
        guard device.protocolScheme == "https" else {
            status = .failed("Turn on Encryption in LocalSend on your phone (Settings → Encryption), then tap Try again on the phone.")
            return Self.page(title: "Turn on Encryption",
                body: "In LocalSend: Settings → Encryption. It lets Ramsha recognise this phone. Then tap Try again.",
                action: ("Try again", "/p/\(token)"))
        }
        do {
            let phone = try await SavedPhone.enroll(device)
            if store.savedPhone == nil { phone.save() } else { phone.add() }
            status = .paired(device.alias)
            Log.pairing.info("paired by QR")
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                self?.stop()
            }
            return Self.page(title: "Paired with \(Self.escape(device.alias))",
                body: "Your Mac will now send to this phone with one key. You can close this page.", success: true)
        } catch {
            status = .failed(error.localizedDescription)
            return Self.page(title: "Couldn't pair", body: Self.escape(error.localizedDescription),
                             action: ("Try again", "/p/\(token)"))
        }
    }

    // MARK: Helpers

    nonisolated private static func respond(_ connection: NWConnection, status: String, html: String) {
        let body = Data(html.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    nonisolated private static func page(title: String, body: String, success: Bool = false,
                                         action: (String, String)? = nil, showDownload: Bool = false) -> String {
        let button = action.map { "<a class=\"btn\" href=\"\($0.1)\">\($0.0)</a>" } ?? ""
        let download = showDownload
            ? "<p class=\"small\">No LocalSend yet? <a href=\"https://localsend.org/download\">Get it free</a>, it's on the App Store and Google Play.</p>"
            : ""
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Ramsha</title><style>
        :root{color-scheme:light dark}body{margin:0;font:17px -apple-system,system-ui,Roboto,sans-serif;background:#0c1f38;color:#fff;
        display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center}
        main{padding:32px 24px;max-width:360px}.icon{font-size:56px;line-height:1;margin-bottom:12px}
        h1{font-size:24px;margin:0 0 10px}p{color:#b9c6d8;line-height:1.45;margin:0 0 18px}.small{font-size:14px}
        a{color:#7fb2ff}.btn{display:inline-block;background:#3d7bff;color:#fff;text-decoration:none;padding:12px 28px;border-radius:12px;font-weight:600}
        </style></head><body><main><div class="icon">\(success ? "✅" : "📱")</div><h1>\(title)</h1><p>\(body)</p>\(button)\(download)
        <p class="small" style="margin-top:28px">Ramsha</p></main></body></html>
        """
    }

    /// This Mac's address on the local network (Wi-Fi or Ethernet).
    static func localIPv4() -> String? {
        var addresses: [(name: String, ip: String)] = []
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return nil }
        defer { freeifaddrs(pointer) }
        for item in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(item.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0,
                  let addr = item.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let ip = String(cString: host)
            let name = String(cString: item.pointee.ifa_name)
            // Private LAN ranges only; skip VPN tunnels.
            guard ip.hasPrefix("192.168.") || ip.hasPrefix("10.") || ip.range(of: #"^172\.(1[6-9]|2\d|3[01])\."#, options: .regularExpression) != nil,
                  !name.hasPrefix("utun"), !name.hasPrefix("bridge") else { continue }
            addresses.append((name, ip))
        }
        return (addresses.first { $0.name == "en0" } ?? addresses.first)?.ip
    }

    static func qrImage(for text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "Q" // room for the app icon in the middle
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: output.extent.width / 2, height: output.extent.height / 2))
    }
}

/// Sheet with the QR code and live status.
struct PairingSheet: View {
    @StateObject private var session: PairingSession
    var onClose: () -> Void

    init(store: RamshaStore, onClose: @escaping () -> Void) {
        _session = StateObject(wrappedValue: PairingSession(store: store))
        self.onClose = onClose
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Pair with your phone")
                .font(.system(size: 17, weight: .bold))
            Text("Open LocalSend on your phone, then point the phone's camera at this code and tap the link.")
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            qrCard.padding(.top, 18)

            statusLine
                .frame(minHeight: 20)
                .padding(.top, 16)

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "lock.shield")
                    .font(.system(size: 14))
                    .foregroundColor(Brand.accent)
                    .frame(width: 16)
                Text("Your phone's identity is checked with its encryption key, so no other device can pretend to be it.")
                    .font(.brandDetail)
                    .foregroundColor(Brand.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Brand.fill))
            .padding(.top, 16)

            HStack {
                Spacer()
                if isPaired {
                    Button("Done", action: onClose)
                        .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", action: onClose)
                        .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                        .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(width: RamshaMetrics.pairingSheetWidth)
        .sheetSurface()
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .onAppear { session.start() }
        .onDisappear { session.stop() }
        .onChange(of: session.status) { status in
            if case .paired = status {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { onClose() }
            }
        }
    }

    private var isPaired: Bool { if case .paired = session.status { return true } else { return false } }

    /// The code on a white card, the app icon in its middle. Once paired it fades behind a green check.
    private var qrCard: some View {
        ZStack {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.white)
                    .shadow(color: .black.opacity(0.12), radius: 7, y: 4)
                if let link = session.link, let image = PairingSession.qrImage(for: link) {
                    Image(nsImage: image)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 168, height: 168)
                        .accessibilityLabel("QR code to pair your phone")
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 36, height: 36)
                        .accessibilityHidden(true)
                } else {
                    ProgressView()
                }
            }
            .opacity(isPaired ? 0.35 : 1)
            if isPaired {
                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundColor(Brand.success)
                    .frame(width: 88, height: 88)
                    .background(Circle().fill(Color(light: 0xFBF1EB, dark: 0x2E1C25)))
                    .shadow(color: Color(hex: 0x4A1C28).opacity(0.22), radius: 20, y: 12)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 200, height: 200)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: isPaired)
    }

    @ViewBuilder
    private var statusLine: some View {
        HStack(spacing: 8) {
            switch session.status {
            case .starting, .waiting:
                Image(systemName: "qrcode.viewfinder").font(.system(size: 13)).foregroundColor(Brand.inkSoft)
                Text("Waiting for your phone…").foregroundColor(Brand.inkSoft)
            case .checking:
                ProgressView().controlSize(.mini)
                Text("Checking your phone…")
            case .paired(let name):
                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.success)
                Text("Paired with \(name)")
            case .failed(let message):
                Image(systemName: "xmark").font(.system(size: 12, weight: .semibold)).foregroundColor(Brand.failed)
                Text(message)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.system(size: 13, weight: .medium))
    }
}
