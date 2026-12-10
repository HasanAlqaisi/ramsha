import Foundation
import Network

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

    var totalSize: Int64 { files.values.reduce(0) { $0 + $1.size } }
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
    func decide(_ request: IncomingPrepare, from ip: String?, completion: @escaping @Sendable (IncomingDecision) -> Void)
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

    /// True when serving HTTPS (the normal case); phones then use encryption to reach the Mac.
    private(set) var usesTLS = false
    var scheme: String { usesTLS ? "https" : "http" }

    /// Set by the menu bar app. When nil, incoming transfers are declined.
    weak var handler: IncomingTransferHandler?

    var listeningPort: Int {
        lock.lock(); defer { lock.unlock() }
        return _port
    }

    func start(responseInfo: @escaping @Sendable () -> Data,
               onDevice: @escaping @Sendable (LocalSendDevice) -> Void) {
        stop()
        self.responseInfo = responseInfo
        self.onDevice = onDevice
        do {
            let params: NWParameters
            if let identity = ClientIdentity.shared.serverIdentity, let secIdentity = sec_identity_create(identity) {
                let tls = NWProtocolTLS.Options()
                sec_protocol_options_set_local_identity(tls.securityProtocolOptions, secIdentity)
                sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
                params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
                usesTLS = true
            } else {
                params = .tcp
                usesTLS = false
            }
            params.allowLocalEndpointReuse = true
            let newListener = try NWListener(using: params, on: .any)
            newListener.stateUpdateHandler = { [weak self] state in
                if case .failed(let error) = state {
                    Log.receive.error("receive server stopped: \(String(describing: error), privacy: .public)")
                }
                if case .ready = state, let port = newListener.port?.rawValue {
                    Log.receive.info("receive server listening on port \(port, privacy: .public)")
                    self?.lock.lock()
                    self?._port = Int(port)
                    self?.lock.unlock()
                }
            }
            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                connection.start(queue: self.queue)
                self.readHeaders(connection, buffer: Data())
            }
            newListener.start(queue: queue)
            listener = newListener
        } catch {
            // Fall back to UDP-only discovery if the TCP listener fails.
            Log.receive.error("receive server couldn't start: \(String(describing: error), privacy: .public)")
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    // MARK: Request parsing

    private struct Request {
        let method: String
        let path: String
        let query: [String: String]
        let headers: [String: String]
        let remoteIP: String?

        var contentLength: Int64? { headers["content-length"].flatMap { Int64($0) } }
        var isChunked: Bool { headers["transfer-encoding"]?.lowercased().contains("chunked") == true }
    }

    private func readHeaders(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var accumulated = buffer
            if let data { accumulated.append(data) }
            let separator = Data("\r\n\r\n".utf8)
            guard let range = accumulated.range(of: separator) else {
                if isComplete || error != nil || accumulated.count > 65536 {
                    connection.cancel()
                } else {
                    self.readHeaders(connection, buffer: accumulated)
                }
                return
            }
            let headerText = String(decoding: accumulated[..<range.lowerBound], as: UTF8.self)
            let rest = Data(accumulated[range.upperBound...])
            guard let request = Self.parse(headerText, endpoint: connection.endpoint) else {
                self.respond(connection, status: 400, body: Data())
                return
            }
            self.route(request, connection: connection, initialBody: rest)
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

    private func route(_ request: Request, connection: NWConnection, initialBody: Data) {
        let path = request.path.replacingOccurrences(of: "/api/localsend/v1/", with: "/api/localsend/v2/")
        switch (request.method, path) {
        case ("POST", "/api/localsend/v2/upload"):
            receiveUpload(request, connection: connection, initialBody: initialBody)
        default:
            readSmallBody(request, connection: connection, buffer: initialBody) { [weak self] body in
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
            prepareUpload(body: body, from: request.remoteIP, connection: connection)

        case ("POST", "/api/localsend/v2/cancel"):
            if let id = request.query["sessionId"] { cancelSession(id) }
            respond(connection, status: 200, body: Data())

        default:
            respond(connection, status: 404, body: Data())
        }
    }

    /// Reads a request body of at most 1 MB (JSON control messages).
    private func readSmallBody(_ request: Request, connection: NWConnection, buffer: Data,
                               completion: @escaping (Data) -> Void) {
        let expected = Int(request.contentLength ?? 0)
        if buffer.count >= expected || expected > 1_048_576 {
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
        var cancelled = false
        let total: Int64

        init(sender: String, saveDirectory: URL, files: [String: IncomingFile]) {
            self.sender = sender
            self.saveDirectory = saveDirectory
            self.files = files
            self.total = files.values.reduce(0) { $0 + $1.size }
            for id in files.keys { tokens[id] = UUID().uuidString }
        }
    }

    private func prepareUpload(body: Data, from ip: String?, connection: NWConnection) {
        guard let request = try? JSONDecoder().decode(IncomingPrepare.self, from: body), !request.files.isEmpty else {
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
        Task { @MainActor [weak self] in
            guard let self, let handler = self.handler else {
                self?.respond(connection, status: 403, body: Data())
                return
            }
            handler.decide(request, from: ip) { decision in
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
            let session = Session(sender: request.info.alias, saveDirectory: directory, files: request.files)
            lock.lock(); sessions[session.id] = session; lock.unlock()
            let body: [String: Any] = ["sessionId": session.id, "files": session.tokens]
            respond(connection, status: 200, body: (try? JSONSerialization.data(withJSONObject: body)) ?? Data())
            emit(.started(sessionId: session.id, sender: session.sender,
                          fileCount: request.files.count, totalBytes: session.total))
        }
    }

    private func cancelSession(_ id: String) {
        lock.lock()
        let session = sessions[id]
        session?.cancelled = true
        sessions[id] = nil
        lock.unlock()
        if let session { emit(.cancelled(sessionId: id, sender: session.sender)) }
    }

    private func receiveUpload(_ request: Request, connection: NWConnection, initialBody: Data) {
        guard let sessionId = request.query["sessionId"], let fileId = request.query["fileId"],
              let token = request.query["token"] else {
            respond(connection, status: 400, body: Data()); return
        }
        lock.lock()
        let session = sessions[sessionId]
        let valid = session?.tokens[fileId] == token && session?.completed[fileId] == nil
        lock.unlock()
        guard let session, valid, let file = session.files[fileId] else {
            respond(connection, status: 403, body: Data()); return
        }

        let destination = Self.destination(for: file.fileName, in: session.saveDirectory)
        let partial = destination.appendingPathExtension("ramsha-part")
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: partial.path, contents: nil)
        } catch {
            Log.receive.error("couldn't create the file in Downloads: \(error.localizedDescription, privacy: .public)")
            respond(connection, status: 500, body: Data()); return
        }
        guard let handle = try? FileHandle(forWritingTo: partial) else {
            respond(connection, status: 500, body: Data()); return
        }

        let writer = UploadWriter(handle: handle, expected: request.isChunked ? nil : (request.contentLength ?? file.size),
                                  chunked: request.isChunked)
        let finish: (Bool) -> Void = { [weak self] success in
            guard let self else { return }
            try? handle.close()
            self.lock.lock()
            let stillActive = self.sessions[sessionId] != nil && !session.cancelled
            self.lock.unlock()
            guard success, stillActive else {
                try? FileManager.default.removeItem(at: partial)
                self.respond(connection, status: success ? 403 : 500, body: Data())
                return
            }
            let final = Self.uniqueURL(destination)
            try? FileManager.default.moveItem(at: partial, to: final)
            self.lock.lock()
            session.completed[fileId] = final
            let done = session.completed.count == session.files.count
            if done { self.sessions[sessionId] = nil }
            self.lock.unlock()
            self.respond(connection, status: 200, body: Data())
            if done {
                self.emit(.finished(sessionId: sessionId, sender: session.sender,
                                    saved: Array(session.completed.values).sorted { $0.path < $1.path }))
            }
        }

        let report: (Int64) -> Void = { [weak self] written in
            guard let self else { return }
            self.lock.lock()
            session.received[fileId] = written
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
            if session.cancelled { finish(false); connection.cancel(); return }
            if let data, !data.isEmpty, writer.consume(data) {
                finish(writer.succeeded); return
            }
            report(writer.written)
            if isComplete || error != nil {
                // Without a length, the end of the stream marks the end of the file.
                finish(writer.expected == nil && !writer.chunked && error == nil)
                return
            }
            self?.readUpload(connection, writer: writer, session: session, report: report, finish: finish)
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
private final class UploadWriter {
    let handle: FileHandle
    let expected: Int64?
    let chunked: Bool
    private(set) var written: Int64 = 0
    private(set) var succeeded = false
    private var chunkBuffer = Data()
    private var chunkRemaining: Int = -1 // -1 = waiting for a size line

    init(handle: FileHandle, expected: Int64?, chunked: Bool) {
        self.handle = handle
        self.expected = expected
        self.chunked = chunked
    }

    /// Returns true when the body is complete (check `succeeded`).
    func consume(_ data: Data) -> Bool {
        if chunked { return consumeChunked(data) }
        guard let expected else {
            write(data); return false
        }
        let needed = Int(expected - written)
        write(data.prefix(needed))
        if written >= expected { succeeded = true; return true }
        return false
    }

    private func write(_ data: Data) {
        guard !data.isEmpty else { return }
        handle.write(data)
        written += Int64(data.count)
    }

    private func consumeChunked(_ data: Data) -> Bool {
        chunkBuffer.append(data)
        let crlf = Data("\r\n".utf8)
        while true {
            if chunkRemaining < 0 {
                guard let range = chunkBuffer.range(of: crlf) else { return false }
                let line = String(decoding: chunkBuffer[..<range.lowerBound], as: UTF8.self)
                let sizeText = line.split(separator: ";").first.map(String.init) ?? ""
                chunkBuffer.removeSubrange(..<range.upperBound)
                guard let size = Int(sizeText.trimmingCharacters(in: .whitespaces), radix: 16) else { return true }
                if size == 0 { succeeded = true; return true }
                chunkRemaining = size
            }
            if chunkBuffer.count < chunkRemaining + 2 {
                if chunkBuffer.count > 0 && chunkBuffer.count <= chunkRemaining {
                    write(chunkBuffer)
                    chunkRemaining -= chunkBuffer.count
                    chunkBuffer.removeAll()
                }
                return false
            }
            write(chunkBuffer.prefix(chunkRemaining))
            chunkBuffer.removeSubrange(..<(chunkBuffer.startIndex + chunkRemaining + 2))
            chunkRemaining = -1
        }
    }
}
