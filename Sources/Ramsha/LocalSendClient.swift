import Foundation

enum LocalSendError: LocalizedError {
    case invalidAddress
    case connection(String)
    /// Nothing accepted the connection, so the device certainly got nothing.
    case unreachable(String)
    case pinRequired
    case rejected
    case busy
    case cancelled
    case httpError(Int, String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .connection(let message), .unreachable(let message):
            return message
        case .invalidAddress:
            return "Invalid IP address."
        case .pinRequired:
            return "Receiver requires a PIN."
        case .rejected:
            return "Transfer was declined on the receiving device."
        case .busy:
            return "Receiver is busy with another transfer."
        case .cancelled:
            return "Transfer cancelled."
        case .httpError(let code, let body):
            if body.isEmpty {
                return "Device returned HTTP \(code)."
            }
            return "Device returned HTTP \(code): \(body)"
        case .invalidResponse:
            return "Unexpected response from device."
        }
    }
}

/// LocalSend v2 HTTP/mTLS client backed by macOS's native `/usr/bin/curl`
/// so self-signed TLS 1.3 + client certificates (mTLS) work reliably with LocalSend 2.0–2.2+.
final class LocalSendClient: @unchecked Sendable {
    var receiverKeyPin: String?
    private let lock = NSLock()
    private var activeProcess: Process?
    private var wasCancelled = false

    func resetCancellation() {
        lock.lock()
        wasCancelled = false
        lock.unlock()
    }

    func cancelActiveTransfer(device: LocalSendDevice? = nil, sessionId: String? = nil) {
        lock.lock()
        wasCancelled = true
        let proc = activeProcess
        activeProcess = nil
        lock.unlock()

        if let proc, proc.isRunning {
            proc.terminate()
        }

        if let device, let sessionId {
            let urlStr = "\(device.baseURLString)/api/localsend/v2/cancel?sessionId=\(sessionId)"
            DispatchQueue.global(qos: .utility).async {
                _ = try? self.runCurlSync(
                    args: [
                        "-sS",
                        "--connect-timeout", "3",
                        "--max-time", "5",
                        "-X", "POST",
                        urlStr
                    ],
                    trackAsActive: false,
                    onProgress: nil
                )
            }
        }
    }

    func probeDevice(ip: String, port: Int) async throws -> LocalSendDevice {
        for scheme in ["https", "http"] {
            let urlStr = "\(scheme)://\(ip):\(port)/api/localsend/v2/info"
            let args = [
                "-sS",
                "--connect-timeout", "3",
                "--max-time", "4",
                "-w", "\n%{http_code}",
                urlStr
            ]

            do {
                let (status, body) = try await runCurl(args: args, trackAsActive: false)
                if status == 200,
                   let info = try? JSONDecoder().decode(DeviceInfoResponse.self, from: body) {
                    return LocalSendDevice(
                        fingerprint: info.fingerprint,
                        alias: info.alias,
                        deviceModel: info.deviceModel,
                        deviceType: info.deviceType,
                        ip: ip,
                        port: port,
                        protocolScheme: scheme,
                        version: info.version ?? "2.1",
                        lastSeen: Date()
                    )
                }
            } catch {
                continue
            }
        }
        throw LocalSendError.connection("Could not reach LocalSend at \(ip):\(port). Make sure LocalSend is open on your phone.")
    }

    enum Presence {
        case present(LocalSendDevice)
        /// Nothing is listening there any more, or another device has the address now.
        case gone
        /// Asleep, or slow Wi-Fi: it may still be there.
        case noAnswer
    }

    /// Asks a device we already know whether LocalSend is still open on it.
    func checkPresence(of device: LocalSendDevice) async -> Presence {
        let args = [
            "-sS",
            "--connect-timeout", "2",
            "--max-time", "3",
            "-w", "\n%{http_code}",
            "\(device.baseURLString)/api/localsend/v2/info"
        ]
        do {
            let (_, body) = try await runCurl(args: args, trackAsActive: false)
            var current = device
            current.lastSeen = Date()
            if let info = try? JSONDecoder().decode(DeviceInfoResponse.self, from: body) {
                guard info.fingerprint.uppercased() == device.fingerprint.uppercased() else { return .gone }
                current.alias = info.alias
            }
            return .present(current)
        } catch LocalSendError.unreachable {
            return .gone
        } catch {
            return .noAnswer
        }
    }

    func prepareUpload(
        to device: LocalSendDevice,
        files: [TransferFile],
        senderAlias: String,
        senderFingerprint: String,
        senderPort: Int = 53317,
        senderProtocol: String = "https",
        pin: String? = nil
    ) async throws -> PrepareUploadResponse? {
        var components = URLComponents(string: "\(device.baseURLString)/api/localsend/v2/prepare-upload")
        if let pin, !pin.isEmpty {
            components?.queryItems = [URLQueryItem(name: "pin", value: pin)]
        }
        guard let urlStr = components?.url?.absoluteString else {
            throw LocalSendError.invalidAddress
        }

        var fileMap: [String: FileMetadataDTO] = [:]
        for file in files {
            fileMap[file.id] = FileMetadataDTO(
                id: file.id,
                fileName: file.fileName,
                size: file.size,
                fileType: file.mimeType,
                sha256: nil,
                preview: file.preview
            )
        }

        let bodyObj = PrepareUploadRequest(
            info: SenderInfo(
                alias: senderAlias,
                version: "2.1",
                deviceModel: "macOS",
                deviceType: "desktop",
                fingerprint: senderFingerprint,
                port: senderPort,
                protocol: senderProtocol,
                download: false
            ),
            files: fileMap
        )

        let bodyData = try JSONEncoder().encode(bodyObj)
        let tmpBody = FileManager.default.temporaryDirectory
            .appendingPathComponent("ramsha-prep-\(UUID().uuidString).json")
        try bodyData.write(to: tmpBody)
        defer { try? FileManager.default.removeItem(at: tmpBody) }

        let args = [
            "-sS",
            "--connect-timeout", "10",
            "--max-time", "120",
            "-X", "POST",
            "-H", "Content-Type: application/json",
            "-H", "Expect:",
            "--data-binary", "@\(tmpBody.path)",
            "-w", "\n%{http_code}",
            urlStr
        ]

        let (status, data) = try await runCurl(args: args, trackAsActive: true)

        switch status {
        case 200:
            return try JSONDecoder().decode(PrepareUploadResponse.self, from: data)
        case 204:
            return nil
        case 401:
            throw LocalSendError.pinRequired
        case 403:
            throw LocalSendError.rejected
        case 409:
            throw LocalSendError.busy
        default:
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw LocalSendError.httpError(status, msg)
        }
    }

    func uploadFile(
        _ file: TransferFile,
        to device: LocalSendDevice,
        sessionId: String,
        token: String,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        var components = URLComponents(string: "\(device.baseURLString)/api/localsend/v2/upload")
        components?.queryItems = [
            URLQueryItem(name: "sessionId", value: sessionId),
            URLQueryItem(name: "fileId", value: file.id),
            URLQueryItem(name: "token", value: token)
        ]
        guard let urlStr = components?.url?.absoluteString else {
            throw LocalSendError.invalidAddress
        }

        // `-T <file> -X POST` streams directly from disk with Content-Length and zero RAM buffering,
        // and `-#` writes live percentage progress to stderr.
        let args = [
            "-#",
            "--connect-timeout", "10",
            "-X", "POST",
            "-H", "Content-Type: application/octet-stream",
            "-H", "Expect:",
            "-T", file.url.path,
            "-w", "\n%{http_code}",
            urlStr
        ]

        let (status, data) = try await runCurl(args: args, trackAsActive: true, onProgress: onProgress)

        if (200...299).contains(status) {
            onProgress(1.0)
        } else {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw LocalSendError.httpError(status, msg)
        }
    }

    // MARK: - Curl Runner

    private func runCurl(
        args: [String],
        trackAsActive: Bool,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> (Int, Data) {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try self.runCurlSync(args: args, trackAsActive: trackAsActive, onProgress: onProgress)
                    continuation.resume(returning: result)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func runCurlSync(
        args: [String],
        trackAsActive: Bool,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> (Int, Data) {
        if let error = ClientIdentity.shared.initializationError { throw error }
        // -k: devices use self-signed certificates; saved ones are checked by their pinned key instead.
        let fullArgs = ["-q", "--globoff", "-k",
                        "--cert", ClientIdentity.shared.certPath, "--key", ClientIdentity.shared.keyPath]
            + (receiverKeyPin.map { ["--proto", "=https", "--pinnedpubkey", $0] } ?? [])
            + args

        var trackedProcess: Process?
        defer {
            if trackAsActive, let proc = trackedProcess {
                lock.lock()
                if activeProcess === proc { activeProcess = nil }
                lock.unlock()
            }
        }

        let stderrHandler: (@Sendable (Data) -> Void)? = onProgress.map { progressHandler in
            { @Sendable chunk in
                guard let text = String(data: chunk, encoding: .utf8) else { return }
                // Parse percentages like " 42.3%" emitted by `curl -#`
                let tokens = text.components(separatedBy: CharacterSet(charactersIn: " \r\n"))
                for token in tokens.reversed() {
                    if token.hasSuffix("%"), let val = Double(token.dropLast()) {
                        progressHandler(min(max(val / 100.0, 0.0), 1.0))
                        break
                    }
                }
            }
        }

        let output = try ProcessRunner.run(
            "/usr/bin/curl",
            arguments: fullArgs,
            prepare: trackAsActive ? { proc in
                self.lock.lock()
                defer { self.lock.unlock() }
                if self.wasCancelled { throw LocalSendError.cancelled }
                self.activeProcess = proc
                trackedProcess = proc
            } : nil,
            onStderr: stderrHandler
        )

        if trackAsActive {
            lock.lock()
            let cancelled = wasCancelled
            lock.unlock()
            if cancelled { throw LocalSendError.cancelled }
        }

        let fullErrStr = String(data: output.stderr, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard output.status == 0 else {
            let cleanErr = fullErrStr.isEmpty ? "Connection failed (curl exit \(output.status))." : fullErrStr
            // 7: couldn't connect (refused, or no such host).
            throw output.status == 7 ? LocalSendError.unreachable(cleanErr) : LocalSendError.connection(cleanErr)
        }

        let outData = output.stdout
        // Split trailing `\n<http_code>` appended by `-w "\n%{http_code}"`
        if let lastNewline = outData.lastIndex(of: UInt8(ascii: "\n")) {
            let codeData = outData[(lastNewline + 1)...]
            let bodyData = outData[..<lastNewline]
            if let codeStr = String(data: codeData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
               let code = Int(codeStr) {
                return (code, Data(bodyData))
            }
        }

        if let codeStr = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let code = Int(codeStr) {
            return (code, Data())
        }

        throw LocalSendError.invalidResponse
    }
}
