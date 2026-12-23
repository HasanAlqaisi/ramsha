import SwiftUI
import AppKit

@MainActor
final class RamshaStore: ObservableObject {
    @Published var files: [TransferFile] = []
    @Published var transferState: TransferState = .idle {
        didSet {
            if Log.caseName(transferState) != Log.caseName(oldValue) {
                Log.send.info("send \(Log.caseName(self.transferState), privacy: .public): \(String(describing: self.transferState), privacy: .private)")
            }
            onShortcutStateChange?(transferState)
        }
    }
    var onShortcutStateChange: ((TransferState) -> Void)?
    /// When My Phone is offline: return true if the files were queued to send later.
    var onPhoneOffline: (([TransferFile]) -> Bool)?
    /// Called by the Done button. Nil means "close the window".
    var onDone: (() -> Void)?
    let discovery: NetworkDiscovery

    init(discovery: NetworkDiscovery? = nil) {
        self.discovery = discovery ?? NetworkDiscovery()
        NotificationCenter.default.addObserver(forName: SavedPhone.changed, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.savedPhone = SavedPhone.load()
                self?.savedDevices = SavedPhone.all()
                self?.sendTarget = SendTarget.current
            }
        }
    }

    func setFiles(_ newFiles: [TransferFile]) {
        files = newFiles
        transferState = .idle
    }
    var isPhoneShortcut = false
    /// True when this run of the shortcut saved the phone for the first time.
    @Published var justEnrolled = false
    /// Opens the QR pairing sheet in the main window.
    @Published var showPairing = false
    /// Opens the Add a Device sheet in the main window.
    @Published var showAddDevice = false
    @Published private(set) var savedPhone: SavedPhone? = SavedPhone.load()
    /// Every saved device; `savedPhone` is the default one.
    @Published private(set) var savedDevices: [SavedPhone] = SavedPhone.all()
    /// Where the window's Send button (and every shortcut) sends: My Phone, another device, or all.
    @Published private(set) var sendTarget: SendTarget = SendTarget.current
    /// Hands the files to the app to send to every saved device, one after another.
    var onSendToAll: (([TransferFile]) -> Void)?
    /// Opens the Settings window (only in the menu bar app).
    var onOpenSettings: (() -> Void)?
    /// Opens the feature tour in its own window.
    var onOpenTour: (() -> Void)?
    var onReportProblem: (() -> Void)?
    var onCheckForUpdates: (() -> Void)?

    /// The saved devices the current send target covers.
    var targetDevices: [SavedPhone] {
        switch sendTarget {
        case .all: return savedDevices
        case .device: return sendTarget.savedDevice.map { [$0] } ?? savedPhone.map { [$0] } ?? []
        case .myPhone: return savedPhone.map { [$0] } ?? []
        }
    }

    func isSaved(_ device: LocalSendDevice) -> Bool {
        savedDevices.contains { $0.fingerprint == device.fingerprint.uppercased() }
    }

    /// Saves a device as an extra device without changing My Phone.
    func addSavedDevice(_ device: LocalSendDevice) {
        enrollError = nil
        enrollingFingerprint = device.fingerprint
        Task {
            defer { enrollingFingerprint = nil }
            do { try await SavedPhone.enroll(device).add() } catch { enrollError = error.localizedDescription }
        }
    }
    @Published var enrollingFingerprint: String?
    @Published var enrollError: String?

    func isSavedPhone(_ device: LocalSendDevice) -> Bool {
        savedPhone?.fingerprint == device.fingerprint.uppercased()
    }

    /// Sends to this saved device instead of My Phone (used by "Send Again").
    var target: SavedPhone?

    func findSavedPhone() {
        guard let savedPhone = target ?? savedPhone else { return }
        findTask?.cancel()
        stopCurrentSend()
        transferState = .findingPhone
        discovery.refresh()
        findTask = Task {
            let deadline = Date().addingTimeInterval(8)
            while Date() < deadline {
                guard !Task.isCancelled else { return }
                if let listed = discovery.onlineDevice(for: savedPhone) {
                    // LocalSend may have closed since the phone was last heard from.
                    let confirmed = await discovery.confirm(listed)
                    guard !Task.isCancelled else { return }
                    if let phone = confirmed {
                        if phone.alias != savedPhone.alias {
                            var renamed = savedPhone
                            renamed.alias = phone.alias
                            if self.target == nil { renamed.save() } else { renamed.add() }
                        }
                        send(to: phone, keyPin: savedPhone.keyPin)
                        return
                    }
                    discovery.refresh() // it may have a new address
                }
                do {
                    try await Task.sleep(nanoseconds: 250_000_000)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled else { return }
            if let onPhoneOffline, onPhoneOffline(files) {
                transferState = .queued(deviceName: savedPhone.displayName)
            } else {
                transferState = .failed(message: "\(savedPhone.displayName) is offline. Open LocalSend on your phone, on the same Wi-Fi, and retry.")
            }
        }
    }

    func selectDevice(_ device: LocalSendDevice) {
        guard isPhoneShortcut else { send(to: device); return }
        transferState = .findingPhone
        findTask?.cancel()
        findTask = Task {
            do {
                let phone = try await SavedPhone.enroll(device)
                guard !Task.isCancelled else { return }
                phone.save()
                savedPhone = phone
                justEnrolled = true
                send(to: device, keyPin: phone.keyPin)
            } catch {
                guard !Task.isCancelled else { return }
                transferState = .failed(message: error.localizedDescription)
            }
        }
    }

    /// Saves a device as "My Phone" without sending anything.
    func makeMyPhone(_ device: LocalSendDevice) {
        enrollError = nil
        enrollingFingerprint = device.fingerprint
        Task {
            defer { enrollingFingerprint = nil }
            do {
                let phone = try await SavedPhone.enroll(device)
                phone.save()
                savedPhone = phone
            } catch {
                enrollError = error.localizedDescription
            }
        }
    }

    func forgetMyPhone() {
        SavedPhone.forget()
        savedPhone = nil
    }

    /// Sends a small text file to the saved phone so the user can check the setup.
    func sendTestFile() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Ramsha test.txt")
        let text = "Hello from Ramsha on your Mac! Direct send works.\n"
        guard (try? Data(text.utf8).write(to: url)) != nil else { return }
        setURLs([url])
        findSavedPhone()
    }
    @Published var manualIP: String = ""
    @Published var manualIPError: String?
    @Published var isProbingManualIP: Bool = false
    @Published var pinInput: String = ""

    /// The current send's own client.
    private var client = LocalSendClient()
    /// Changes whenever a send starts, is replaced or is cancelled.
    private var currentAttempt = UUID()
    private var findTask: Task<Void, Never>?
    private var sendTask: Task<Void, Never>?
    private var currentSessionId: String?
    private var currentTargetDevice: LocalSendDevice?
    private var currentKeyPin: String?

    func setURLs(_ urls: [URL]) {
        let expanded = TransferFile.expand(urls: urls)
        if !expanded.isEmpty {
            self.files = expanded
            self.transferState = .idle
        }
    }

    func pickFilesFromDialog() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Select"
        if panel.runModal() == .OK {
            setURLs(panel.urls)
        }
    }

    func addManualIP() {
        manualIPError = nil
        isProbingManualIP = true
        let ip = manualIP
        Task {
            let result = await discovery.probeManualIP(ip)
            isProbingManualIP = false
            switch result {
            case .success:
                manualIP = ""
                manualIPError = nil
            case .failure(let error):
                manualIPError = error.localizedDescription
            }
        }
    }

    func send(to device: LocalSendDevice, pin: String? = nil, keyPin: String? = nil) {
        guard !files.isEmpty else { return }
        findTask?.cancel()
        findTask = nil
        stopCurrentSend()
        let attempt = currentAttempt
        let client = LocalSendClient()
        client.receiverKeyPin = keyPin
        self.client = client
        currentKeyPin = keyPin
        discovery.rememberDevice(device)
        currentTargetDevice = device
        let originalFiles = files
        sendTask = Task {
            var filesToSend = originalFiles
            defer { MediaShrinker.discard(filesToSend) } // delete the smaller copies once done
            filesToSend = await prepareFiles(originalFiles, attempt: attempt)
            guard attempt == currentAttempt else { return } // cancelled meanwhile
            SendTurns.join(attempt, for: device)
            defer { SendTurns.leave(attempt, for: device) }
            do {
                if !SendTurns.isFirst(attempt, for: device) {
                    transferState = .waitingTurn(deviceName: device.alias)
                    while !SendTurns.isFirst(attempt, for: device) {
                        try await Task.sleep(nanoseconds: 250_000_000)
                    }
                }
                try checkCurrent(attempt)
                transferState = .waitingForAcceptance(deviceName: device.alias)
                let prep = try await client.prepareUpload(
                    to: device,
                    files: filesToSend,
                    senderAlias: discovery.localAlias,
                    senderFingerprint: discovery.localFingerprint,
                    senderPort: discovery.registerServer.listeningPort,
                    senderProtocol: discovery.registerServer.scheme,
                    pin: pin
                )
                try checkCurrent(attempt)

                guard let prep else {
                    RecentSends.shared.record(originalFiles, to: device)
                    transferState = .completed(deviceName: device.alias, fileCount: filesToSend.count)
                    return
                }

                currentSessionId = prep.sessionId

                let sentCount = try await upload(filesToSend, accepted: prep, to: device, with: client, attempt: attempt)
                try checkCurrent(attempt)
                currentSessionId = nil
                RecentSends.shared.record(originalFiles, to: device)
                transferState = .completed(deviceName: device.alias, fileCount: sentCount)
            } catch {
                // Whoever cancelled or replaced this send has already set the new state.
                guard attempt == currentAttempt else { return }
                switch error {
                case LocalSendError.pinRequired:
                    pinInput = ""
                    transferState = .pinRequired(device: device)
                case LocalSendError.cancelled, is CancellationError:
                    transferState = .idle
                case LocalSendError.unreachable where keyPin != nil && currentSessionId == nil:
                    // The saved phone left before it got anything, so the send can wait for it.
                    discovery.drop(device)
                    if let onPhoneOffline, onPhoneOffline(originalFiles) {
                        transferState = .queued(deviceName: device.alias)
                    } else {
                        transferState = .failed(message: error.localizedDescription)
                    }
                default:
                    transferState = .failed(message: error.localizedDescription)
                }
            }
        }
    }

    /// Zips folders and shrinks big photos and videos, when those settings are on.
    private func prepareFiles(_ files: [TransferFile], attempt: UUID) async -> [TransferFile] {
        var files = files
        if FolderZipper.isEnabled && FolderZipper.needsWork(files) {
            transferState = .preparing
            files = await FolderZipper.process(files)
            guard attempt == currentAttempt else { return files }
        }
        if MediaShrinker.isEnabled && MediaShrinker.needsWork(files) {
            transferState = .preparing
            files = await MediaShrinker.process(files)
        }
        return files
    }

    /// Uploads the files the phone accepted (it can take only some of them) and returns how many.
    private func upload(_ files: [TransferFile], accepted: PrepareUploadResponse, to device: LocalSendDevice,
                        with client: LocalSendClient, attempt: UUID) async throws -> Int {
        let acceptedFiles = files.filter { accepted.files[$0.id] != nil }
        let totalBytes = acceptedFiles.reduce(Int64(0)) { $0 + $1.size }
        var bytesBefore: Int64 = 0
        for (idx, file) in acceptedFiles.enumerated() {
            try checkCurrent(attempt)
            guard let token = accepted.files[file.id] else { continue }
            let alreadySent = bytesBefore
            let uploading = { (sentBytes: Int64) in
                TransferState.uploading(
                    deviceName: device.alias,
                    currentFileIndex: idx + 1,
                    totalFiles: acceptedFiles.count,
                    fileName: file.fileName,
                    sentBytes: sentBytes,
                    totalBytes: totalBytes
                )
            }
            transferState = uploading(alreadySent)

            try await client.uploadFile(file, to: device, sessionId: accepted.sessionId, token: token) { progress in
                let sentBytes = alreadySent + Int64(Double(file.size) * progress)
                Task { @MainActor in
                    // Updates can arrive late: after this file, or after this send was replaced.
                    guard attempt == self.currentAttempt,
                          case .uploading(_, idx + 1, _, _, let shown, _) = self.transferState,
                          sentBytes > shown else { return }
                    self.transferState = uploading(sentBytes)
                }
            }
            bytesBefore += file.size
        }
        return acceptedFiles.count
    }

    private func checkCurrent(_ attempt: UUID) throws {
        guard attempt == currentAttempt else { throw LocalSendError.cancelled }
    }

    /// Ends the send that is running, if any. From here on it can't change the state any more.
    private func stopCurrentSend() {
        currentAttempt = UUID()
        sendTask?.cancel()
        sendTask = nil
        client.cancelActiveTransfer(device: currentTargetDevice, sessionId: currentSessionId)
        currentSessionId = nil
    }

    func submitPIN(for device: LocalSendDevice) {
        let pin = pinInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pin.isEmpty else { return }
        send(to: device, pin: pin, keyPin: currentKeyPin)
    }

    /// Sends the selected files to the current send target, looking it up on the network first.
    func sendToMyPhone() {
        guard !files.isEmpty else { return }
        // A shortcut's own window already knows its device (`target`); only the main window follows the send target.
        if !isPhoneShortcut {
            if sendTarget == .all, let onSendToAll {
                onSendToAll(files)
                clearFiles()
                return
            }
            target = sendTarget.savedDevice
        }
        findSavedPhone()
    }

    /// Repeats the last attempt: same device if we reached one, otherwise look for My Phone again.
    func retry() {
        if let device = currentTargetDevice, let saved = target ?? savedPhone,
           saved.fingerprint == device.fingerprint.uppercased() {
            findSavedPhone() // it may be away, or have a new address
        } else if let device = currentTargetDevice {
            send(to: device, keyPin: currentKeyPin)
        } else if savedPhone != nil {
            findSavedPhone()
        } else {
            transferState = .idle
        }
    }

    func clearFiles() {
        files = []
        transferState = .idle
    }

    func cancelTransfer() {
        findTask?.cancel()
        findTask = nil
        stopCurrentSend()
        currentTargetDevice = nil
        transferState = .idle
    }

    var totalSizeFormatted: String {
        let total = files.reduce(Int64(0)) { $0 + $1.size }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

/// Lines up sends to the same device: LocalSend takes one at a time and refuses the others as "busy".
/// Several can start together, for example when a phone with waiting sends comes back.
@MainActor
private enum SendTurns {
    private static var lines: [String: [UUID]] = [:]

    static func join(_ attempt: UUID, for device: LocalSendDevice) {
        lines[device.fingerprint, default: []].append(attempt)
    }

    static func isFirst(_ attempt: UUID, for device: LocalSendDevice) -> Bool {
        lines[device.fingerprint]?.first == attempt
    }

    static func leave(_ attempt: UUID, for device: LocalSendDevice) {
        lines[device.fingerprint]?.removeAll { $0 == attempt }
        if lines[device.fingerprint]?.isEmpty == true { lines[device.fingerprint] = nil }
    }
}
