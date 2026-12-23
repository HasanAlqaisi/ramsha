import Foundation
import Darwin
import Network

private final class MulticastTransport: @unchecked Sendable {
    private let multicastGroup = "224.0.0.167"
    private let multicastPort: UInt16 = 53317

    private let listenerQueue = DispatchQueue(label: "app.tryramsha.ramsha.multicast.listen", qos: .userInitiated)
    private let sendQueue = DispatchQueue(label: "app.tryramsha.ramsha.multicast.send", qos: .userInitiated)
    private let lock = NSLock()
    private var socketFD: Int32 = -1
    private var running = false

    var isRunning: Bool {
        lock.lock()
        defer { lock.unlock() }
        return running
    }

    func start(
        onDevice: @escaping @Sendable (LocalSendDevice) -> Void,
        onStatus: @escaping @Sendable (String?) -> Void
    ) -> Bool {
        lock.lock()
        if running {
            lock.unlock()
            return false
        }
        running = true
        lock.unlock()

        listenerQueue.async { [weak self] in
            self?.runMulticastLoop(onDevice: onDevice, onStatus: onStatus)
        }
        return true
    }

    func stop() {
        lock.lock()
        running = false
        let fd = socketFD
        socketFD = -1
        lock.unlock()

        if fd >= 0 {
            Darwin.close(fd)
        }
    }

    func sendAnnouncement(_ data: Data) {
        sendQueue.async { [weak self] in
            self?.broadcastPacket(data)
        }
    }

    private func runMulticastLoop(
        onDevice: @escaping @Sendable (LocalSendDevice) -> Void,
        onStatus: @escaping @Sendable (String?) -> Void
    ) {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else {
            onStatus("Could not open UDP socket for discovery.")
            stop()
            return
        }

        var reuse: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuse, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &reuse, socklen_t(MemoryLayout<Int32>.size))

        var timeout = timeval(tv_sec: 0, tv_usec: 500_000)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var bindAddr = sockaddr_in()
        bindAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        bindAddr.sin_family = sa_family_t(AF_INET)
        bindAddr.sin_port = multicastPort.bigEndian
        bindAddr.sin_addr = in_addr(s_addr: INADDR_ANY.bigEndian)

        let bindResult = withUnsafePointer(to: &bindAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindResult == 0 else {
            Darwin.close(fd)
            onStatus("Port 53317 busy — try Connect by IP or close other discovery apps.")
            stop()
            return
        }

        var multiAddr = in_addr()
        inet_pton(AF_INET, multicastGroup, &multiAddr)

        let interfaces = activeIPv4Interfaces()
        if interfaces.isEmpty {
            var mreq = ip_mreq(imr_multiaddr: multiAddr, imr_interface: in_addr(s_addr: INADDR_ANY.bigEndian))
            setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &mreq, socklen_t(MemoryLayout<ip_mreq>.size))
        } else {
            for ifaceAddr in interfaces {
                var mreq = ip_mreq(imr_multiaddr: multiAddr, imr_interface: ifaceAddr)
                setsockopt(fd, IPPROTO_IP, IP_ADD_MEMBERSHIP, &mreq, socklen_t(MemoryLayout<ip_mreq>.size))
            }
        }

        lock.lock()
        socketFD = fd
        lock.unlock()

        var buffer = [UInt8](repeating: 0, count: 8192)
        var senderAddr = sockaddr_in()
        var senderAddrLen = socklen_t(MemoryLayout<sockaddr_in>.size)

        while isRunning {
            senderAddrLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let bytesRead = withUnsafeMutablePointer(to: &senderAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    recvfrom(fd, &buffer, buffer.count, 0, sockPtr, &senderAddrLen)
                }
            }

            if bytesRead > 0 {
                let data = Data(buffer[0..<bytesRead])
                var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                var addrCopy = senderAddr.sin_addr
                inet_ntop(AF_INET, &addrCopy, &ipBuf, socklen_t(INET_ADDRSTRLEN))
                let senderIP = String(cString: ipBuf)

                if let announcement = try? JSONDecoder().decode(MulticastAnnouncement.self, from: data) {
                    let device = LocalSendDevice(
                        fingerprint: announcement.fingerprint,
                        alias: announcement.alias,
                        deviceModel: announcement.deviceModel,
                        deviceType: announcement.deviceType,
                        ip: senderIP,
                        port: announcement.port,
                        protocolScheme: announcement.protocol.lowercased() == "http" ? "http" : "https",
                        version: announcement.version,
                        lastSeen: Date()
                    )
                    onDevice(device)
                }
            }
        }

        lock.lock()
        let currentFD = socketFD
        socketFD = -1
        lock.unlock()
        if currentFD >= 0 {
            Darwin.close(currentFD)
        }
    }

    private func broadcastPacket(_ data: Data) {
        let sendFD = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard sendFD >= 0 else { return }
        defer { Darwin.close(sendFD) }

        var ttl: UInt8 = 2
        setsockopt(sendFD, IPPROTO_IP, IP_MULTICAST_TTL, &ttl, socklen_t(MemoryLayout<UInt8>.size))

        var destAddr = sockaddr_in()
        destAddr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        destAddr.sin_family = sa_family_t(AF_INET)
        destAddr.sin_port = multicastPort.bigEndian
        inet_pton(AF_INET, multicastGroup, &destAddr.sin_addr)

        let interfaces = activeIPv4Interfaces()
        let targets = interfaces.isEmpty ? [in_addr(s_addr: INADDR_ANY.bigEndian)] : interfaces

        for var iface in targets {
            setsockopt(sendFD, IPPROTO_IP, IP_MULTICAST_IF, &iface, socklen_t(MemoryLayout<in_addr>.size))
            data.withUnsafeBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return }
                withUnsafePointer(to: &destAddr) { ptr in
                    ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                        _ = sendto(sendFD, base, data.count, 0, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    private func activeIPv4Interfaces() -> [in_addr] {
        NetworkInterfaces.activeIPv4().filter(\.supportsMulticast).map(\.address)
    }
}

@MainActor
final class NetworkDiscovery: ObservableObject {
    @Published private(set) var devices: [LocalSendDevice] = [] {
        didSet {
            if devices.count != oldValue.count {
                Log.discovery.info("devices on the network: \(self.devices.count, privacy: .public)")
            }
        }
    }
    @Published private(set) var isScanning: Bool = false
    @Published var statusMessage: String?

    let localFingerprint: String
    let localAlias: String

    private let defaultPort = 53317
    private let maxDevices = 64
    private let transport = MulticastTransport()
    /// Answers discovery and, when a handler is attached, receives files.
    let registerServer = LocalSendServer()
    private var announceTimer: Timer?

    private let recentIPsKey = "Ramsha.recentDeviceIPs"
    private let probeClient = LocalSendClient()

    /// Open devices answer every announcement (one each 3 s), so one that misses a round is asked directly.
    private let quietAfter: TimeInterval = 4
    /// How long a device that neither answers nor refuses stays listed.
    private let noAnswerLimit: TimeInterval = 10
    private let maxPresenceChecks = 4
    private var checkingPresence: Set<String> = []

    init() {
        self.localFingerprint = ClientIdentity.shared.fingerprint
        self.localAlias = Host.current().localizedName ?? "Mac"
    }

    deinit {
        transport.stop()
        registerServer.stop()
    }

    func start() {
        statusMessage = nil

        let alias = localAlias
        let fingerprint = localFingerprint
        let regServer = registerServer

        registerServer.start(
            responseInfo: {
                let info = SenderInfo(
                    alias: alias,
                    version: "2.1",
                    deviceModel: "macOS",
                    deviceType: "desktop",
                    fingerprint: fingerprint,
                    port: regServer.listeningPort,
                    protocol: regServer.scheme,
                    download: false
                )
                return (try? JSONEncoder().encode(info)) ?? Data("{}".utf8)
            },
            onDevice: { [weak self] device in
                Task { @MainActor in
                    self?.upsertDevice(device)
                }
            }
        )

        let didStart = transport.start(
            onDevice: { [weak self] device in
                Task { @MainActor in
                    self?.upsertDevice(device)
                }
            },
            onStatus: { [weak self] msg in
                Task { @MainActor in
                    self?.statusMessage = msg
                }
            }
        )

        isScanning = true

        if didStart {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                self?.sendAnnouncement()
                self?.probeRecentIPs()
            }

            announceTimer?.invalidate()
            announceTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    self?.checkQuietDevices()
                    self?.sendAnnouncement()
                    self?.pruneStaleDevices()
                }
            }
        } else {
            sendAnnouncement()
            probeRecentIPs()
        }
    }

    func refresh() {
        statusMessage = nil
        if !transport.isRunning {
            start()
        } else {
            sendAnnouncement()
            probeRecentIPs()
        }
    }

    func stop() {
        announceTimer?.invalidate()
        announceTimer = nil
        isScanning = false
        transport.stop()
        registerServer.stop()
    }

    func probeManualIP(_ rawIP: String) async -> Result<LocalSendDevice, Error> {
        let trimmed = rawIP.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(LocalSendError.invalidAddress)
        }

        let parts = trimmed.split(separator: ":", maxSplits: 1)
        let host = String(parts[0])
        let port = parts.count == 2 ? (Int(parts[1]) ?? defaultPort) : defaultPort

        do {
            let device = try await probeClient.probeDevice(ip: host, port: port)
            upsertDevice(device)
            saveRecentIP("\(host):\(port)")
            return .success(device)
        } catch {
            return .failure(error)
        }
    }

    /// The saved device as it is on the network now, or nil when it's away.
    /// Saved devices are recognised by their encryption key, so one that turned encryption off doesn't count.
    func onlineDevice(for saved: SavedPhone) -> LocalSendDevice? {
        devices.first { $0.protocolScheme == "https" && $0.fingerprint.uppercased() == saved.fingerprint }
    }

    func rememberDevice(_ device: LocalSendDevice) {
        saveRecentIP("\(device.ip):\(device.port)")
    }

    private func sendAnnouncement() {
        let payload = MulticastAnnouncement(
            alias: localAlias,
            version: "2.1",
            deviceModel: "macOS",
            deviceType: "desktop",
            fingerprint: localFingerprint,
            port: registerServer.listeningPort,
            protocol: registerServer.scheme,
            download: false,
            announce: true,
            announcement: true
        )

        guard let data = try? JSONEncoder().encode(payload) else { return }
        transport.sendAnnouncement(data)
    }

    private func saveRecentIP(_ entry: String) {
        var list = UserDefaults.standard.stringArray(forKey: recentIPsKey) ?? []
        list.removeAll { $0 == entry }
        list.insert(entry, at: 0)
        if list.count > 8 {
            list = Array(list.prefix(8))
        }
        UserDefaults.standard.set(list, forKey: recentIPsKey)
    }

    private func probeRecentIPs() {
        let list = UserDefaults.standard.stringArray(forKey: recentIPsKey) ?? []
        for entry in list {
            let parts = entry.split(separator: ":", maxSplits: 1)
            let host = String(parts[0])
            let port = parts.count == 2 ? (Int(parts[1]) ?? defaultPort) : defaultPort
            Task {
                if let device = try? await probeClient.probeDevice(ip: host, port: port) {
                    await MainActor.run {
                        self.upsertDevice(device)
                    }
                }
            }
        }
    }

    private func upsertDevice(_ device: LocalSendDevice) {
        guard device.fingerprint != localFingerprint else { return }
        if let idx = devices.firstIndex(where: { $0.fingerprint == device.fingerprint || ($0.ip == device.ip && $0.port == device.port) }) {
            devices[idx] = device
        } else {
            // Anyone on the network can announce, so keep the list bounded.
            if devices.count >= maxDevices { pruneStaleDevices() }
            guard devices.count < maxDevices else { return }
            devices.append(device)
            devices.sort { $0.alias.localizedCaseInsensitiveCompare($1.alias) == .orderedAscending }
        }
    }

    /// Makes sure a listed device is still there before sending to it. Drops it from the list if it isn't.
    func confirm(_ device: LocalSendDevice) async -> LocalSendDevice? {
        if case .present(let current) = await probeClient.checkPresence(of: device) {
            upsertDevice(current)
            return current
        }
        drop(device)
        return nil
    }

    /// Takes a device off the list, unless it was heard from since `device` was read.
    func drop(_ device: LocalSendDevice) {
        devices.removeAll { $0.fingerprint == device.fingerprint && $0.lastSeen <= device.lastSeen }
    }

    /// LocalSend doesn't say goodbye when it closes, so ask the devices that went quiet.
    private func checkQuietDevices() {
        let quiet = devices
            .filter { $0.lastSeen < Date().addingTimeInterval(-quietAfter) && !checkingPresence.contains($0.fingerprint) }
            .sorted { $0.lastSeen < $1.lastSeen }
            .prefix(max(0, maxPresenceChecks - checkingPresence.count))
        for device in quiet {
            checkingPresence.insert(device.fingerprint)
            Task {
                let presence = await probeClient.checkPresence(of: device)
                checkingPresence.remove(device.fingerprint)
                switch presence {
                case .present(let current):
                    // Only refresh a device that is still listed as it was when we asked.
                    if devices.contains(device) { upsertDevice(current) }
                case .gone:
                    drop(device)
                case .noAnswer:
                    if device.lastSeen < Date().addingTimeInterval(-noAnswerLimit) { drop(device) }
                }
            }
        }
    }

    private func pruneStaleDevices() {
        let cutoff = Date().addingTimeInterval(-30)
        devices.removeAll { $0.lastSeen < cutoff }
    }
}
