import Foundation
import CryptoKit

/// Manages a persistent self-signed client TLS certificate & private key (mTLS)
/// required by LocalSend v2.1/v2.2+ servers.
final class ClientIdentity: @unchecked Sendable {
    static let shared = ClientIdentity()

    let certPath: String
    let keyPath: String
    let fingerprint: String
    private(set) var initializationError: Error?

    private init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Ramsha", isDirectory: true)
        // A versioned filename migrates existing v1 certificates while preserving their key.
        let certURL = dir.appendingPathComponent("client-cert-v3.pem")
        let keyURL = dir.appendingPathComponent("client-key.pem")
        certPath = certURL.path
        keyPath = keyURL.path

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: keyURL.path) {
                try Self.runOpenSSL(["genrsa", "-out", keyURL.path, "2048"])
                try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyURL.path)
            }
            if !fm.fileExists(atPath: certURL.path) {
                try Self.issueCertificate(certURL: certURL, keyURL: keyURL)
            }
            guard let digest = Self.computeSHA256Fingerprint(certURL: certURL) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            fingerprint = digest
        } catch {
            initializationError = error
            fingerprint = ""
        }
    }

    private static func issueCertificate(certURL: URL, keyURL: URL) throws {
        let fm = FileManager.default
        let tmp = certURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: tmp) }
        let config = tmp.appendingPathComponent("openssl.cnf")
        try """
        [req]
        distinguished_name = dn
        x509_extensions = client
        [dn]
        [client]
        basicConstraints = CA:FALSE
        keyUsage = digitalSignature
        extendedKeyUsage = clientAuth
        """.write(to: config, atomically: true, encoding: .utf8)
        let issued = tmp.appendingPathComponent("cert.pem")
        try runOpenSSL(["req", "-new", "-x509", "-sha256", "-key", keyURL.path,
                        "-days", "3650", "-subj", "/CN=Ramsha", "-config", config.path,
                        "-out", issued.path])
        try fm.moveItem(at: issued, to: certURL)
    }

    /// The same certificate and key as a TLS server identity, so the Mac can receive over HTTPS.
    /// Its fingerprint is unchanged, so phones see the same device.
    lazy var serverIdentity: SecIdentity? = {
        guard initializationError == nil else { return nil }
        let dir = URL(fileURLWithPath: certPath).deletingLastPathComponent()
        let p12 = dir.appendingPathComponent("server-identity-v3.p12")
        let password = "ramsha"
        if !FileManager.default.fileExists(atPath: p12.path) {
            do {
                try Self.runOpenSSL(["pkcs12", "-export", "-inkey", keyPath, "-in", certPath,
                                     "-name", "Ramsha", "-passout", "pass:\(password)", "-out", p12.path])
                try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: p12.path)
            } catch {
                return nil
            }
        }
        guard let data = try? Data(contentsOf: p12) else { return nil }
        var options: [String: Any] = [kSecImportExportPassphrase as String: password]
        if #available(macOS 15.0, *) { options[kSecImportToMemoryOnly as String] = true }
        var items: CFArray?
        guard SecPKCS12Import(data as CFData, options as CFDictionary, &items) == errSecSuccess,
              let first = (items as? [[String: Any]])?.first,
              let identity = first[kSecImportItemIdentity as String] else { return nil }
        return (identity as! SecIdentity)
    }()

    private static func runOpenSSL(_ arguments: [String]) throws {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        proc.arguments = arguments
        let errors = Pipe()
        proc.standardError = errors
        try proc.run()
        let detail = errors.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw NSError(domain: "Ramsha.Identity", code: Int(proc.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: String(decoding: detail, as: UTF8.self)])
        }
    }

    private static func computeSHA256Fingerprint(certURL: URL) -> String? {
        guard let pem = try? String(contentsOf: certURL, encoding: .utf8) else { return nil }
        let base64 = pem
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined()
        guard let der = Data(base64Encoded: base64) else { return nil }
        let digest = SHA256.hash(data: der)
        return digest.map { String(format: "%02X", $0) }.joined()
    }
}
