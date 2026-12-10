import Foundation
import UniformTypeIdentifiers

struct LocalSendDevice: Identifiable, Hashable, Codable {
    let fingerprint: String
    var alias: String
    var deviceModel: String?
    var deviceType: String?
    var ip: String
    var port: Int
    var protocolScheme: String // "https" or "http"
    var version: String
    var lastSeen: Date

    var id: String { fingerprint }

    var baseURLString: String {
        "\(protocolScheme)://\(ip):\(port)"
    }

    var systemIconName: String {
        switch (deviceType ?? "").lowercased() {
        case "mobile":
            return "iphone"
        case "tablet":
            return "ipad"
        case "desktop", "laptop":
            return "laptopcomputer"
        case "web":
            return "globe"
        case "server", "headless":
            return "server.rack"
        default:
            return "smartphone"
        }
    }

    var subtitle: String {
        if let model = deviceModel, !model.isEmpty, model != alias {
            return "\(model) • \(ip)"
        }
        return ip
    }
}

struct TransferFile: Identifiable, Hashable {
    let id: String
    let url: URL
    let fileName: String
    let size: Int64
    let mimeType: String
    /// Text shown by LocalSend as a message instead of a file (text/plain only).
    var preview: String?

    init(url: URL, relativeName: String? = nil) throws {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        self.id = UUID().uuidString
        self.url = url
        self.fileName = relativeName ?? url.lastPathComponent
        self.size = Int64(values.fileSize ?? 0)
        self.mimeType = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
    }

    static func expand(urls: [URL]) -> [TransferFile] {
        var result: [TransferFile] = []
        let fm = FileManager.default

        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                let baseName = url.lastPathComponent
                let basePath = url.standardizedFileURL.path
                if let enumerator = fm.enumerator(
                    at: url,
                    includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for case let fileURL as URL in enumerator {
                        let res = try? fileURL.resourceValues(forKeys: [.isRegularFileKey])
                        guard res?.isRegularFile == true else { continue }
                        let fullPath = fileURL.standardizedFileURL.path
                        let rel = fullPath.hasPrefix(basePath + "/")
                            ? baseName + "/" + String(fullPath.dropFirst(basePath.count + 1))
                            : fileURL.lastPathComponent
                        if let tf = try? TransferFile(url: fileURL, relativeName: rel) {
                            result.append(tf)
                        }
                    }
                }
            } else {
                if let tf = try? TransferFile(url: url) {
                    result.append(tf)
                }
            }
        }
        return result
    }
}

enum TransferState: Equatable {
    case idle
    case findingPhone
    /// Making big photos and videos smaller before sending.
    case preparing
    case waitingForAcceptance(deviceName: String)
    case pinRequired(device: LocalSendDevice)
    case uploading(deviceName: String, currentFileIndex: Int, totalFiles: Int, fileName: String, progress: Double)
    case completed(deviceName: String, fileCount: Int)
    /// My Phone was offline; the files wait and send when it comes back.
    case queued(deviceName: String)
    case failed(message: String)
}

// MARK: - LocalSend v2 Protocol DTOs

struct MulticastAnnouncement: Codable {
    let alias: String
    let version: String
    let deviceModel: String?
    let deviceType: String?
    let fingerprint: String
    let port: Int
    let `protocol`: String
    let download: Bool?
    let announce: Bool?
    let announcement: Bool?
}

struct DeviceInfoResponse: Codable {
    let alias: String
    let version: String?
    let deviceModel: String?
    let deviceType: String?
    let fingerprint: String
    let download: Bool?
}

struct PrepareUploadRequest: Codable {
    let info: SenderInfo
    let files: [String: FileMetadataDTO]
}

struct SenderInfo: Codable {
    let alias: String
    let version: String
    let deviceModel: String
    let deviceType: String
    let fingerprint: String
    let port: Int
    let `protocol`: String
    let download: Bool
}

struct FileMetadataDTO: Codable {
    let id: String
    let fileName: String
    let size: Int64
    let fileType: String
    let sha256: String?
    let preview: String?
}

struct PrepareUploadResponse: Codable {
    let sessionId: String
    let files: [String: String] // fileId -> token
}
