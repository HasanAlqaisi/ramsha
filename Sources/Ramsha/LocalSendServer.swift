import Foundation
import CryptoKit
import Network
import Security

// MARK: - Incoming transfer types

struct IncomingSender: Decodable, Sendable {
    let alias: String
    let fingerprint: String?
    let deviceModel: String?
    let deviceType: String?
    let port: Int?
}

struct IncomingFile: Decodable, Sendable {
    let id: String
    let fileName: String
    let size: Int64
    let fileType: String?
    let preview: String?
}

struct IncomingPrepare: Decodable, Sendable {
    let info: IncomingSender
    let files: [String: IncomingFile]

    /// LocalSend sends a lone text/plain item with a preview as a "message", not a file.
    var messageText: String? {
        guard files.count == 1, let file = files.values.first,
              (file.fileType ?? "").hasPrefix("text/"), let text = file.preview else { return nil }
        return text
    }

    var totalSize: Int64 {
        files.values.reduce(0) { sum, file in
            let (next, overflow) = sum.addingReportingOverflow(max(0, file.size))
            return overflow ? Int64.max : next
        }
    }
}

enum IncomingDecision: Sendable {
    case accept(saveTo: URL)
    case decline
    case message
}

enum ReceiveEvent: Sendable {
    case started(sessionId: String, sender: String, fileCount: Int, totalBytes: Int64)
    case progress(sessionId: String, receivedBytes: Int64, totalBytes: Int64)
    case finished(sessionId: String, sender: String, saved: [URL])
    case cancelled(sessionId: String, sender: String)
}

/// Main-actor side that decides whether to accept and shows progress.
@MainActor
protocol IncomingTransferHandler: AnyObject {
    func decide(_ request: IncomingPrepare, peerFingerprint: String?, completion: @escaping @Sendable (IncomingDecision) -> Void)
    func handle(_ event: ReceiveEvent)
}

// MARK: - Server

/// HTTP server for LocalSend v2: answers discovery (`/register`, `/info`) and, when a handler is
/// attached, receives files (`/prepare-upload`, `/upload`, `/cancel`). Uploads stream straight to disk.
final class LocalSendServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.tryramsha.ramsha.server", qos: .userInitiated)
    private var listener: NWListener?
    private let lock = NSLock()
    private var _port: Int = 53317
    private var responseInfo: (@Sendable () -> Data)?
    private var onDevice: (@Sendable (LocalSendDevice) -> Void)?
    private var sessions: [String: Session] = [:]
    private var openConnections = 0

    /// LocalSend's standard port; phones try it first. Another free port is used when it's taken.
    private static let preferredPort: NWEndpoint.Port = 53317
    private static let maxConnections = 64
    /// How long a connection gets to send its headers and any small (non-upload) body.
    private static let readTimeout: TimeInterval = 30
    /// A transfer with no bytes or requests for this long is dropped.
    private static let sessionIdleTimeout: TimeInterval = 60
    private static let maxSmallBody = 16 << 20
    private static let maxFileSize: Int64 = 1 << 50

    /// True when serving HTTPS (the normal case); phones then use encryption to reach the Mac.
    private var _usesTLS = false
    var usesTLS: Bool {
        lock.lock(); defer { lock.unlock() }
        return _usesTLS
    }
    var scheme: String { usesTLS ? "https" : "http" }

    /// Set by the menu bar app. When nil, incoming transfers are declined.
    weak var handler: IncomingTransferHandler?

    var listeningPort: Int {
        lock.lock(); defer { lock.unlock() }
        return _port
    }

    /// Starts listening. Does nothing if already listening, so the port stays the same.
    func start(responseInfo: @escaping @Sendable () -> Data,
               onDevice: @escaping @Sendable (LocalSendDevice) -> Void) {
        lock.lock()
        let running = listener != nil
        if !running {
            self.responseInfo = responseInfo
            self.onDevice = onDevice
        }
        lock.unlock()
        guard !running else { return }
        startListener(on: Self.preferredPort)
    }

    private func startListener(on port: NWEndpoint.Port) {
        do {
            let params: NWParameters
            let tlsEnabled: Bool
            if let identity = ClientIdentity.shared.serverIdentity, let secIdentity = sec_identity_create(identity) {
                let tls = NWProtocolTLS.Options()
                sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
                sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
                // Request a client certificate (mTLS, standard in LocalSend v2.1+) so auto-accept
                // authenticates the sender cryptographically on this connection rather than by IP.
                sec_protocol_options_set_peer_authentication_required(tls.securityProtocolOptions, true)
                sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, completion in
                    // LocalSend devices use self-signed certificates; trust is decided by matching
                    // the leaf certificate's SHA-256 fingerprint against saved devices.
                    completion(true)
                }, queue)
                params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
                tlsEnabled = true
            } else {
                params = .tcp
                tlsEnabled = false
            }
            // No reuse on the standard port, so binding fails (and we move on) if another app has it.
            params.allowLocalEndpointReuse = port == .any
            let newListener = try NWListener(using: params, on: port)
            newListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    guard let bound = newListener.port?.rawValue else { return }
                    Log.receive.info("receive server listening on port \(bound, privacy: .public)")
                    self.lock.lock()
                    if self.listener === newListener { self._port = Int(bound) }
                    self.lock.unlock()
                case .waiting(let error) where port == .any:
                    Log.receive.info("receive server waiting: \(String(describing: error), privacy: .public)")
                case .failed(let error), .waiting(let error):
                    newListener.cancel()
                    self.lock.lock()
                    let current = self.listener === newListener
                    if current { self.listener = nil }
                    self.lock.unlock()
                    if current && port != .any {
                        Log.receive.info("port \(port.rawValue, privacy: .public) is taken, using another: \(String(describing: error), privacy: .public)")
                        self.startListener(on: .any)
                    } else {
                        Log.receive.error("receive server stopped: \(String(describing: error), privacy: .public)")
                    }
                default:
                    break
                }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else { connection.cancel(); return }
                self.accept(connection)
            }
            lock.lock()
            listener = newListener
            _usesTLS = tlsEnabled
            if port != .any { _port = Int(port.rawValue) }
            lock.unlock()
            newListener.start(queue: queue)
        } catch {
            if port != .any {
                startListener(on: .any)
                return
            }
            // Fall back to UDP-only discovery if the TCP listener fails.
            Log.receive.error("receive server couldn't start: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        lock.lock()
        let old = listener
        listener = nil
        let activeSessions = Array(sessions.values)
        sessions.removeAll()
        for session in activeSessions {
            session.cancelled = true
        }
        let uploads = activeSessions.flatMap { Array($0.uploads.values) }
        for session in activeSessions {
            session.uploads = [:]
        }
        lock.unlock()
        old?.cancel()
        activeSessions.forEach { $0.idleTimer?.cancel() }
        uploads.forEach { $0.cancel() }
    }

    /// Caps open connections and gives each one `readTimeout` to send its request.
    private func accept(_ connection: NWConnection) {
        lock.lock()
        let full = openConnections >= Self.maxConnections
        if !full { openConnections += 1 }
        lock.unlock()
        guard !full else { connection.cancel(); return }

        let deadline = DispatchWorkItem { [weak connection] in connection?.cancel() }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed:
                connection.cancel()
            case .cancelled:
                deadline.cancel()
                guard let self else { return }
                self.lock.lock()
                self.openConnections -= 1
                self.lock.unlock()
            default:
                break
            }
        }
        queue.asyncAfter(deadline: .now() + Self.readTimeout, execute: deadline)
        connection.start(queue: queue)
        readHeaders(connection, buffer: Data(), deadline: deadline)
    }

    // MARK: Request parsing

    private struct Request {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let remoteIP: String?

        var contentLength: Int64? { headers["content-length"].flatMap { Int64($0) } }
        var hasInvalidContentLength: Bool { headers["content-length"] != nil && contentLength == nil }
        var isChunked: Bool { headers["transfer-encoding"]?.lowercased().contains("chunked") == true }
    }

    private func readHeaders(_ connection: NWConnection, buffer: Data, deadline: DispatchWorkItem) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var accumulated = buffer
            if let data { accumulated.append(data) }
            let separator = Data("\r\n\r\n".utf8)
            guard let range = accumulated.range(of: separator) else {
                if isComplete || error != nil || accumulated.count > 65536 {
                    connection.cancel()
                } else {
                    self.readHeaders(connection, buffer: accumulated, deadline: deadline)
                }
                return
            }
            let headerText = String(decoding: accumulated[..<range.lowerBound], as: UTF8.self)
            let rest = Data(accumulated[range.upperBound...])
            guard let request = Self.parse(headerText, endpoint: connection.endpoint) else {
                self.respond(connection, status: 400, body: Data())
                return
            }
            self.route(request, connection: connection, initialBody: rest, deadline: deadline)
        }
    }

    private static func parse(_ text: String, endpoint: NWEndpoint) -> Request? {
        var lines = text.components(separatedBy: "\r\n")
        guard !lines.isEmpty else { return nil }
        let parts = lines.removeFirst().split(separator: " ")
        guard parts.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let components = URLComponents(string: String(parts[1]))
        var query: [String: String] = [:]
        for item in components?.queryItems ?? [] { query[item.name] = item.value ?? "" }

        var remoteIP: String?
        if case .hostPort(let host, _) = endpoint {
            let hostString = "\(host)"
            let trimmed = hostString.hasPrefix("::ffff:") ? String(hostString.dropFirst(7)) : hostString
            remoteIP = trimmed.split(separator: "%").first.map(String.init)
        }
        return Request(method: String(parts[0]).uppercased(), path: components?.path ?? String(parts[1]),
                       query: query, headers: headers, remoteIP: remoteIP)
    }

    // MARK: Routing

    private func route(_ request: Request, connection: NWConnection, initialBody: Data, deadline: DispatchWorkItem) {
        let path = request.path.replacingOccurrences(of: "/api/localsend/v1/", with: "/api/localsend/v2/")
        switch (request.method, path) {
        case ("POST", "/api/localsend/v2/upload"):
            // Uploads can take as long as they need; the session's idle timeout covers stalls.
            deadline.cancel()
            receiveUpload(request, connection: connection, initialBody: initialBody)
        default:
            readSmallBody(request, connection: connection, buffer: initialBody) { [weak self] body in
                deadline.cancel()
                self?.handleSmall(request, path: path, body: body, connection: connection)
            }
        }
    }

    private func handleSmall(_ request: Request, path: String, body: Data, connection: NWConnection) {
        switch (request.method, path) {
        case ("POST", "/api/localsend/v2/register"):
            if let reg = try? JSONDecoder().decode(MulticastAnnouncement.self, from: body),
               let ip = request.remoteIP, !ip.isEmpty {
                onDevice?(LocalSendDevice(
                    fingerprint: reg.fingerprint, alias: reg.alias, deviceModel: reg.deviceModel,
                    deviceType: reg.deviceType, ip: ip, port: reg.port,
                    protocolScheme: reg.protocol.lowercased() == "http" ? "http" : "https",
                    version: reg.version, lastSeen: Date()))
            }
            respond(connection, status: 200, body: responseInfo?() ?? Data("{}".utf8))

        case ("GET", "/api/localsend/v2/info"), ("POST", "/api/localsend/v2/info"):
            respond(connection, status: 200, body: responseInfo?() ?? Data("{}".utf8))

        case ("POST", "/api/localsend/v2/prepare-upload"), ("POST", "/api/localsend/v2/send-request"):
            prepareUpload(body: body, connection: connection)

        case ("POST", "/api/localsend/v2/cancel"):
            if let id = request.query["sessionId"] { endSession(id) }
            respond(connection, status: 200, body: Data())

        default:
            respond(connection, status: 404, body: Data())
        }
    }

    /// Reads a request body of at most 16 MB (JSON control messages). Anything bigger, or a
    /// negative length, gets a 400.
    private func readSmallBody(_ request: Request, connection: NWConnection, buffer: Data,
                               completion: @escaping (Data) -> Void) {
        guard !request.hasInvalidContentLength else {
            respond(connection, status: 400, body: Data())
            return
        }
        let length = request.contentLength ?? 0
        guard length >= 0, length <= Int64(Self.maxSmallBody) else {
            respond(connection, status: 400, body: Data())
            return
        }
        let expected = Int(length)
        if buffer.count >= expected {
            completion(Data(buffer.prefix(expected)))
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            var accumulated = buffer
            if let data { accumulated.append(data) }
            if isComplete || error != nil || accumulated.count >= expected {
                completion(Data(accumulated.prefix(expected)))
            } else {
                self?.readSmallBody(request, connection: connection, buffer: accumulated, completion: completion)
            }
        }
    }

    // MARK: Receiving

    private final class Session {
        let id = UUID().uuidString
        let sender: String
        let saveDirectory: URL
        let files: [String: IncomingFile]
        var tokens: [String: String] = [:]
        var received: [String: Int64] = [:]
        var completed: [String: URL] = [:]
        /// Connections uploading right now, by file id.
        var uploads: [String: NWConnection] = [:]
        var cancelled = false
        var lastActivity = Date()
        var idleTimer: DispatchSourceTimer?
        let total: Int64

        init(sender: String, saveDirectory: URL, files: [String: IncomingFile], total: Int64) {
            self.sender = sender
            self.saveDirectory = saveDirectory
            self.files = files
            self.total = total
            for id in files.keys { tokens[id] = UUID().uuidString }
        }
    }

    /// The total size, or nil if any size is negative or absurd (or the sum would overflow).
    private static func validatedTotal(_ files: [String: IncomingFile]) -> Int64? {
        var total: Int64 = 0
        for file in files.values {
            guard file.size >= 0, file.size < maxFileSize else { return nil }
            let (sum, overflow) = total.addingReportingOverflow(file.size)
            guard !overflow else { return nil }
            total = sum
        }
        return total
    }

    /// Uppercase hex SHA-256 of the peer's TLS leaf certificate on this connection, if any.
    private static func peerCertificateFingerprint(for connection: NWConnection) -> String? {
        guard let metadata = connection.metadata(definition: NWProtocolTLS.definition) as? NWProtocolTLS.Metadata else {
            return nil
        }
        var leafDER: Data?
        sec_protocol_metadata_access_peer_certificate_chain(metadata.securityProtocolMetadata) { cert in
            guard leafDER == nil else { return }
            let secCert = sec_certificate_copy_ref(cert).takeRetainedValue()
            leafDER = SecCertificateCopyData(secCert) as Data
        }
        guard let der = leafDER else { return nil }
        return SHA256.hash(data: der).map { String(format: "%02X", $0) }.joined()
    }

    private func prepareUpload(body: Data, connection: NWConnection) {
        guard let request = try? JSONDecoder().decode(IncomingPrepare.self, from: body), !request.files.isEmpty,
              Self.validatedTotal(request.files) != nil else {
            respond(connection, status: 400, body: Data())
            return
        }
        lock.lock()
        let busy = sessions.values.contains { !$0.cancelled && $0.completed.count < $0.files.count }
        lock.unlock()
        if busy {
            respond(connection, status: 409, body: Data("{\"message\":\"Busy\"}".utf8))
            return
        }
        let peerFingerprint = Self.peerCertificateFingerprint(for: connection)
        Task { @MainActor [weak self] in
            guard let self, let handler = self.handler else {
                self?.respond(connection, status: 403, body: Data())
                return
            }
            handler.decide(request, peerFingerprint: peerFingerprint) { decision in
                self.queue.async { self.finishPrepare(request, decision: decision, connection: connection) }
            }
        }
    }

    private func finishPrepare(_ request: IncomingPrepare, decision: IncomingDecision, connection: NWConnection) {
        switch decision {
        case .decline:
            respond(connection, status: 403, body: Data())
        case .message:
            respond(connection, status: 204, body: Data())
        case .accept(let directory):
            let session = Session(sender: request.info.alias, saveDirectory: directory, files: request.files,
                                  total: Self.validatedTotal(request.files) ?? 0)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 10, repeating: 10)
            timer.setEventHandler { [weak self, weak session] in
                guard let self, let session else { return }
                self.lock.lock()
                let idle = Date().timeIntervalSince(session.lastActivity) > Self.sessionIdleTimeout
                self.lock.unlock()
                if idle {
                    Log.receive.info("transfer went quiet, dropping it")
                    self.endSession(session.id)
                }
            }
            session.idleTimer = timer
            lock.lock(); sessions[session.id] = session; lock.unlock()
            timer.resume()
            let body: [String: Any] = ["sessionId": session.id, "files": session.tokens]
            respond(connection, status: 200, body: (try? JSONSerialization.data(withJSONObject: body)) ?? Data())
            emit(.started(sessionId: session.id, sender: session.sender,
                          fileCount: request.files.count, totalBytes: session.total))
        }
    }

    /// Drops a transfer that was cancelled, failed or went quiet: closes its uploads and resets the receive UI.
    private func endSession(_ id: String) {
        lock.lock()
        let session = sessions.removeValue(forKey: id)
        session?.cancelled = true
        let uploads = session.map { Array($0.uploads.values) } ?? []
        session?.uploads = [:]
        lock.unlock()
        guard let session else { return }
        session.idleTimer?.cancel()
        uploads.forEach { $0.cancel() }
        emit(.cancelled(sessionId: id, sender: session.sender))
    }

    private func receiveUpload(_ request: Request, connection: NWConnection, initialBody: Data) {
        guard let sessionId = request.query["sessionId"], let fileId = request.query["fileId"],
              let token = request.query["token"] else {
            respond(connection, status: 400, body: Data()); return
        }
        lock.lock()
        let session = sessions[sessionId]
        let file = session?.files[fileId]
        let valid = file != nil && session?.tokens[fileId] == token && session?.completed[fileId] == nil
            && session?.uploads[fileId] == nil
        lock.unlock()
        guard let session, valid, let file else {
            respond(connection, status: 403, body: Data()); return
        }
        if !request.isChunked && request.hasInvalidContentLength {
            respond(connection, status: 400, body: Data()); return
        }
        let length = request.isChunked ? nil : request.contentLength
        if let length, length < 0 || length > file.size {
            respond(connection, status: 400, body: Data()); return
        }
        lock.lock()
        guard session.uploads[fileId] == nil, !session.cancelled else {
            lock.unlock()
            respond(connection, status: 403, body: Data()); return
        }
        session.uploads[fileId] = connection
        session.lastActivity = Date()
        lock.unlock()

        let destination = Self.destination(for: file.fileName, in: session.saveDirectory)
        let partial = Self.uniqueURL(Self.partialURL(for: fileId, in: session.saveDirectory))
        let handle: FileHandle
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: partial.path, contents: nil)
            handle = try FileHandle(forWritingTo: partial)
        } catch {
            Log.receive.error("couldn't create the file in Downloads: \(error.localizedDescription, privacy: .public)")
            lock.lock(); session.uploads[fileId] = nil; lock.unlock()
            respond(connection, status: 500, body: Data())
            endSession(sessionId)
            return
        }

        let writer = UploadWriter(handle: handle, expected: request.isChunked ? nil : (length ?? file.size),
                                  limit: file.size, chunked: request.isChunked)
        let finish: (Bool) -> Void = { [weak self] success in
            guard let self else { return }
            try? handle.close()
            self.lock.lock()
            session.uploads[fileId] = nil
            let stillActive = self.sessions[sessionId] != nil && !session.cancelled
            self.lock.unlock()
            guard success, stillActive else {
                try? FileManager.default.removeItem(at: partial)
                self.respond(connection, status: success ? 403 : 500, body: Data())
                // A failed file fails the transfer, so the phone can send again.
                if !success { self.endSession(sessionId) }
                return
            }
            let final = Self.uniqueURL(destination)
            do {
                try FileManager.default.moveItem(at: partial, to: final)
            } catch {
                Log.receive.error("couldn't save received file: \(error.localizedDescription, privacy: .public)")
                try? FileManager.default.removeItem(at: partial)
                self.respond(connection, status: 500, body: Data())
                self.endSession(sessionId)
                return
            }
            Self.markQuarantined(final)
            self.lock.lock()
            session.completed[fileId] = final
            session.lastActivity = Date()
            let done = session.completed.count == session.files.count
            if done { self.sessions[sessionId] = nil }
            self.lock.unlock()
            self.respond(connection, status: 200, body: Data())
            if done {
                session.idleTimer?.cancel()
                self.emit(.finished(sessionId: sessionId, sender: session.sender,
                                    saved: Array(session.completed.values).sorted { $0.path < $1.path }))
            }
        }

        let report: (Int64) -> Void = { [weak self] written in
            guard let self else { return }
            self.lock.lock()
            session.received[fileId] = written
            session.lastActivity = Date()
            let sum = session.received.values.reduce(0, +)
            self.lock.unlock()
            self.emit(.progress(sessionId: sessionId, receivedBytes: sum, totalBytes: session.total))
        }

        if writer.consume(initialBody) {
            finish(writer.succeeded)
        } else {
            readUpload(connection, writer: writer, session: session, report: report, finish: finish)
        }
    }

    private func readUpload(_ connection: NWConnection, writer: UploadWriter, session: Session,
                            report: @escaping (Int64) -> Void, finish: @escaping (Bool) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            self.lock.lock()
            let cancelled = session.cancelled
            self.lock.unlock()
            if cancelled { finish(false); connection.cancel(); return }
            if let data, !data.isEmpty, writer.consume(data) {
                finish(writer.succeeded); return
            }
            report(writer.written)
            if isComplete || error != nil {
                // Without a length, the end of the stream marks the end of the file.
                finish(writer.expected == nil && !writer.chunked && error == nil)
                return
            }
            self.readUpload(connection, writer: writer, session: session, report: report, finish: finish)
        }
    }

    // MARK: Helpers

    private func emit(_ event: ReceiveEvent) {
        Task { @MainActor [weak self] in self?.handler?.handle(event) }
    }

    private func respond(_ connection: NWConnection, status: Int, body: Data) {
        let reason = [200: "OK", 204: "No Content", 400: "Bad Request", 403: "Forbidden",
                      404: "Not Found", 409: "Conflict", 500: "Internal Server Error"][status] ?? "OK"
        var data = Data("HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
        data.append(body)
        connection.send(content: data, completion: .contentProcessed { _ in connection.cancel() })
    }

    /// Keeps folder structure ("Photos/a.jpg") but never lets a name escape the save folder.
    static func destination(for fileName: String, in directory: URL) -> URL {
        let parts = fileName.split(whereSeparator: { $0 == "/" || $0 == "\\" })
            .map(String.init)
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
            .map { $0.replacingOccurrences(of: ":", with: "-") }
        var url = directory
        for part in parts { url.appendPathComponent(part) }
        return parts.isEmpty ? directory.appendingPathComponent("Received file") : url
    }

    /// Where a file is written while it arrives. Named by file id, so same-named files don't share it.
    static func partialURL(for fileId: String, in directory: URL) -> URL {
        let safe = String(fileId.unicodeScalars.prefix(64).map { scalar -> Character in
            let allowed = scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-" || scalar == "_")
            return allowed ? Character(scalar) : "_"
        })
        return directory.appendingPathComponent("\(safe.isEmpty ? "file" : safe).ramsha-part")
    }

    /// Marks a received file as downloaded, so Gatekeeper checks it when it's opened.
    static func markQuarantined(_ url: URL) {
        var url = url
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineAgentNameKey as String: "Ramsha",
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
        ]
        do {
            try url.setResourceValues(values)
        } catch {
            Log.receive.error("couldn't mark a received file as downloaded: \(error.localizedDescription, privacy: .public)")
        }
    }

    static func uniqueURL(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        for n in 2...9999 {
            let name = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            let candidate = url.deletingLastPathComponent().appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return url
    }
}

/// Writes an upload body to disk, handling Content-Length and chunked encoding.
/// Never writes more than `limit` (the size the sender declared); going over fails the upload.
private final class UploadWriter {
    let handle: FileHandle
    let expected: Int64?
    let limit: Int64
    let chunked: Bool
    private(set) var written: Int64 = 0
    private(set) var succeeded = false
    private var chunkBuffer = Data()
    private var chunkRemaining: Int = -1 // -1 = waiting for a size line

    init(handle: FileHandle, expected: Int64?, limit: Int64, chunked: Bool) {
        self.handle = handle
        self.expected = expected
        self.limit = limit
        self.chunked = chunked
    }

    /// Returns true when the body is complete or has failed (check `succeeded`).
    func consume(_ data: Data) -> Bool {
        if chunked { return consumeChunked(data) }
        guard let expected else {
            return !write(data)
        }
        let needed = Int(max(0, expected - written))
        guard write(data.prefix(needed)) else { return true }
        if written >= expected { succeeded = true; return true }
        return false
    }

    /// False if the data would go past `limit` or the disk write failed (e.g. the disk is full).
    private func write(_ data: Data) -> Bool {
        guard !data.isEmpty else { return true }
        guard Int64(data.count) <= limit - written else {
            Log.receive.error("upload is bigger than the sender said, stopping it")
            return false
        }
        do {
            try handle.write(contentsOf: data)
        } catch {
            Log.receive.error("couldn't write a received file: \(error.localizedDescription, privacy: .public)")
            return false
        }
        written += Int64(data.count)
        return true
    }

    private func consumeChunked(_ data: Data) -> Bool {
        chunkBuffer.append(data)
        let crlf = Data("\r\n".utf8)
        while true {
            if chunkRemaining < 0 {
                guard let range = chunkBuffer.range(of: crlf) else {
                    // A size line is a few bytes; a long run without one isn't chunked encoding.
                    return chunkBuffer.count > 1024
                }
                let line = String(decoding: chunkBuffer[..<range.lowerBound], as: UTF8.self)
                let sizeText = line.split(separator: ";").first.map(String.init) ?? ""
                chunkBuffer.removeSubrange(..<range.upperBound)
                guard let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16),
                      size >= 0, Int64(size) <= limit - written else { return true }
                if size == 0 { succeeded = true; return true }
                chunkRemaining = size
            }
            if chunkBuffer.count < chunkRemaining + 2 {
                if chunkBuffer.count > 0 && chunkBuffer.count <= chunkRemaining {
                    guard write(chunkBuffer) else { return true }
                    chunkRemaining -= chunkBuffer.count
                    chunkBuffer.removeAll()
                }
                return false
            }
            guard write(chunkBuffer.prefix(chunkRemaining)) else { return true }
            chunkBuffer.removeSubrange(..<(chunkBuffer.startIndex + chunkRemaining + 2))
            chunkRemaining = -1
        }
    }
}
