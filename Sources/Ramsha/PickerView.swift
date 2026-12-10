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
        sendTask?.cancel()
        transferState = .findingPhone
        discovery.refresh()
        findTask = Task {
            for _ in 0..<32 {
                guard !Task.isCancelled else { return }
                if let target = discovery.devices.first(where: {
                    $0.protocolScheme == "https" && $0.fingerprint.uppercased() == savedPhone.fingerprint
                }) {
                    if target.alias != savedPhone.alias {
                        var renamed = savedPhone
                        renamed.alias = target.alias
                        if self.target == nil { renamed.save() } else { renamed.add() }
                    }
                    send(to: target, keyPin: savedPhone.keyPin)
                    return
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
        Task {
            do {
                let phone = try await SavedPhone.enroll(device)
                phone.save()
                savedPhone = phone
                justEnrolled = true
                send(to: device, keyPin: phone.keyPin)
            } catch {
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

    private let client = LocalSendClient()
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
        sendTask?.cancel()
        client.resetCancellation()
        client.receiverKeyPin = keyPin
        currentKeyPin = keyPin
        discovery.rememberDevice(device)
        currentTargetDevice = device
        currentSessionId = nil
        let originalFiles = files
        sendTask = Task {
            var filesToSend = originalFiles
            defer { MediaShrinker.discard(filesToSend) } // delete the smaller copies once done
            let zip = FolderZipper.isEnabled && FolderZipper.needsWork(filesToSend)
            if zip {
                transferState = .preparing
                filesToSend = await FolderZipper.process(filesToSend)
                guard !Task.isCancelled, case .preparing = transferState else { return } // cancelled meanwhile
            }
            if MediaShrinker.isEnabled && MediaShrinker.needsWork(filesToSend) {
                transferState = .preparing
                filesToSend = await MediaShrinker.process(filesToSend)
                guard !Task.isCancelled, case .preparing = transferState else { return } // cancelled meanwhile
            }
            guard !Task.isCancelled else { return }
            transferState = .waitingForAcceptance(deviceName: device.alias)
            do {
                let prep = try await client.prepareUpload(
                    to: device,
                    files: filesToSend,
                    senderAlias: discovery.localAlias,
                    senderFingerprint: discovery.localFingerprint,
                    senderPort: discovery.registerServer.listeningPort,
                    senderProtocol: discovery.registerServer.scheme,
                    pin: pin
                )

                guard !Task.isCancelled else { throw LocalSendError.cancelled }

                guard let prep else {
                    RecentSends.shared.record(originalFiles, to: device)
                    transferState = .completed(deviceName: device.alias, fileCount: filesToSend.count)
                    return
                }

                currentSessionId = prep.sessionId

                let acceptedFiles = filesToSend.filter { prep.files[$0.id] != nil }
                for (idx, file) in acceptedFiles.enumerated() {
                    guard !Task.isCancelled else { throw LocalSendError.cancelled }
                    guard let token = prep.files[file.id] else { continue }
                    transferState = .uploading(
                        deviceName: device.alias,
                        currentFileIndex: idx + 1,
                        totalFiles: acceptedFiles.count,
                        fileName: file.fileName,
                        progress: 0
                    )

                    try await client.uploadFile(
                        file,
                        to: device,
                        sessionId: prep.sessionId,
                        token: token
                    ) { progress in
                        Task { @MainActor in
                            if case .uploading = self.transferState {
                                self.transferState = .uploading(
                                    deviceName: device.alias,
                                    currentFileIndex: idx + 1,
                                    totalFiles: acceptedFiles.count,
                                    fileName: file.fileName,
                                    progress: progress
                                )
                            }
                        }
                    }
                }

                guard !Task.isCancelled else { throw LocalSendError.cancelled }
                RecentSends.shared.record(originalFiles, to: device)
                transferState = .completed(deviceName: device.alias, fileCount: acceptedFiles.count)
            } catch LocalSendError.pinRequired {
                pinInput = ""
                transferState = .pinRequired(device: device)
            } catch LocalSendError.cancelled {
                transferState = .idle
            } catch is CancellationError {
                transferState = .idle
            } catch {
                guard !Task.isCancelled else {
                    transferState = .idle
                    return
                }
                transferState = .failed(message: error.localizedDescription)
            }
        }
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
        if let device = currentTargetDevice {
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
        sendTask?.cancel()
        sendTask = nil
        client.cancelActiveTransfer(device: currentTargetDevice, sessionId: currentSessionId)
        currentSessionId = nil
        currentTargetDevice = nil
        transferState = .idle
    }

    var totalSizeFormatted: String {
        let total = files.reduce(Int64(0)) { $0 + $1.size }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

