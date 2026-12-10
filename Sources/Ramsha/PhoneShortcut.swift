import AppKit
import SwiftUI
import CryptoKit

struct SavedPhone: Codable {
    let fingerprint: String
    let keyPin: String
    var alias: String?

    /// Legacy single-phone key (migrated into the list below).
    static let preference = "Ramsha.savedPhone"
    private static let listKey = "Ramsha.savedDevices"
    private static let defaultKey = "Ramsha.defaultDevice"
    static let changed = Notification.Name("Ramsha.savedPhoneChanged")

    var displayName: String { alias ?? "your phone" }

    // MARK: Saved devices. The default one is "My Phone", used by every shortcut.

    static func all() -> [SavedPhone] {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: listKey),
           let list = try? JSONDecoder().decode([SavedPhone].self, from: data) {
            return list
        }
        // Migrate the single saved phone from earlier versions.
        if let data = defaults.data(forKey: preference),
           let legacy = try? JSONDecoder().decode(SavedPhone.self, from: data) {
            store([legacy], default: legacy.fingerprint, notify: false)
            defaults.removeObject(forKey: preference)
            return [legacy]
        }
        return []
    }

    /// The default device ("My Phone").
    static func load() -> SavedPhone? {
        let list = all()
        let fingerprint = UserDefaults.standard.string(forKey: defaultKey)
        return list.first { $0.fingerprint == fingerprint } ?? list.first
    }

    /// Saves this device and makes it the default.
    func save() {
        Self.upsert(self, makeDefault: true)
    }

    /// Saves this device without changing the default (unless there is none yet).
    func add() {
        Self.upsert(self, makeDefault: Self.load() == nil)
    }

    /// Forgets the default device; the next saved one becomes the default.
    static func forget() {
        if let current = load() { remove(current.fingerprint) }
    }

    static func remove(_ fingerprint: String) {
        let list = all().filter { $0.fingerprint != fingerprint }
        let current = UserDefaults.standard.string(forKey: defaultKey)
        store(list, default: current == fingerprint ? list.first?.fingerprint : current)
    }

    static func makeDefault(_ fingerprint: String) {
        store(all(), default: fingerprint)
    }

    private static func upsert(_ device: SavedPhone, makeDefault: Bool) {
        var list = all()
        if let index = list.firstIndex(where: { $0.fingerprint == device.fingerprint }) {
            list[index] = device
        } else {
            list.append(device)
        }
        let current = UserDefaults.standard.string(forKey: defaultKey)
        store(list, default: makeDefault ? device.fingerprint : (current ?? device.fingerprint))
    }

    private static func store(_ list: [SavedPhone], default fingerprint: String?, notify: Bool = true) {
        let defaults = UserDefaults.standard
        defaults.set(try? JSONEncoder().encode(list), forKey: listKey)
        if let fingerprint { defaults.set(fingerprint, forKey: defaultKey) } else { defaults.removeObject(forKey: defaultKey) }
        if notify { NotificationCenter.default.post(name: changed, object: nil) }
    }

    static func enroll(_ device: LocalSendDevice) async throws -> SavedPhone {
        guard device.protocolScheme == "https" else {
            throw LocalSendError.connection("Enable encryption in LocalSend to save this device.")
        }
        return try await Task.detached {
            let identity = ClientIdentity.shared
            let details = try capture("/usr/bin/curl", ["-q", "-gksS", "--max-time", "5",
                "--cert", identity.certPath, "--key", identity.keyPath, "-o", "/dev/null",
                "-w", "%{certs}", "--", device.baseURLString + "/api/localsend/v2/info"])
            guard let start = details.range(of: "-----BEGIN CERTIFICATE-----"),
                  let end = details[start.lowerBound...].range(of: "-----END CERTIFICATE-----") else {
                throw LocalSendError.invalidResponse
            }
            let pem = String(details[start.lowerBound..<end.upperBound])
            guard let der = decodePEM(pem),
                  SHA256.hash(data: der).map({ String(format: "%02X", $0) }).joined() == device.fingerprint.uppercased() else {
                throw LocalSendError.connection("The device certificate does not match its advertised identity.")
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(pem.utf8).write(to: url)
            defer { try? FileManager.default.removeItem(at: url) }
            let key = try capture("/usr/bin/openssl", ["x509", "-in", url.path, "-pubkey", "-noout"])
            guard let spki = decodePEM(key) else { throw LocalSendError.invalidResponse }
            return SavedPhone(fingerprint: device.fingerprint.uppercased(),
                              keyPin: "sha256//" + Data(SHA256.hash(data: spki)).base64EncodedString(),
                              alias: device.alias)
        }.value
    }

    /// True when the device at this address proves it holds this saved device's key.
    /// The name and ID a sender claims can be copied; the key can't.
    static func verify(_ phone: SavedPhone, ip: String, port: Int) async -> Bool {
        await Task.detached {
            let identity = ClientIdentity.shared
            let host = ip.contains(":") ? "[\(ip)]" : ip
            let output = try? capture("/usr/bin/curl", ["-q", "-gks", "--max-time", "3",
                "--cert", identity.certPath, "--key", identity.keyPath, "--pinnedpubkey", phone.keyPin,
                "-o", "/dev/null", "-w", "%{http_code}", "--", "https://\(host):\(port)/api/localsend/v2/info"])
            return output?.trimmingCharacters(in: .whitespacesAndNewlines) == "200"
        }.value
    }

    private static func decodePEM(_ pem: String) -> Data? {
        Data(base64Encoded: pem.split(whereSeparator: \.isNewline).filter { !$0.hasPrefix("-----") }.joined())
    }

    private static func capture(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw LocalSendError.connection("Could not verify the phone. Open LocalSend and retry.")
        }
        return String(decoding: data, as: UTF8.self)
    }
}

/// Where sends go when no device is named: My Phone, one other saved device, or all of them.
/// Kept apart from "My Phone" (the default device), so picking a send target never changes
/// which device is yours. Shared by the menu bar, the window and every shortcut.
enum SendTarget: Equatable {
    case myPhone
    case device(String) // fingerprint of a saved device
    case all

    private static let key = "Ramsha.sendTarget"

    /// The stored choice, falling back to My Phone when it no longer makes sense
    /// (the device was forgotten, it is now My Phone, or fewer than two devices are saved).
    static var current: SendTarget {
        let saved = SavedPhone.all()
        let myPhone = SavedPhone.load()?.fingerprint
        let raw = UserDefaults.standard.string(forKey: key)
            ?? (Settings.flag(Settings.sendToAllKey, default: false) ? "all" : nil) // earlier "All devices" switch
        switch raw {
        case "all"?:
            return saved.count > 1 ? .all : .myPhone
        case let fingerprint? where fingerprint != "myPhone":
            guard fingerprint != myPhone, saved.contains(where: { $0.fingerprint == fingerprint }) else { return .myPhone }
            return .device(fingerprint)
        default:
            return .myPhone
        }
    }

    static func set(_ target: SendTarget) {
        let value: String
        switch target {
        case .myPhone: value = "myPhone"
        case .all: value = "all"
        case .device(let fingerprint): value = fingerprint == SavedPhone.load()?.fingerprint ? "myPhone" : fingerprint
        }
        UserDefaults.standard.set(value, forKey: key)
        UserDefaults.standard.set(target == .all, forKey: Settings.sendToAllKey)
        NotificationCenter.default.post(name: SavedPhone.changed, object: nil)
    }

    /// The saved device to send to, or nil for My Phone / all devices.
    var savedDevice: SavedPhone? {
        guard case .device(let fingerprint) = self else { return nil }
        return SavedPhone.all().first { $0.fingerprint == fingerprint }
    }
}

/// Separate short-lived process started by the Finder "Send to My Phone" Quick Action.
@MainActor
final class PhoneShortcut: NSObject, NSApplicationDelegate {
    private var sender: DirectSender?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let urls = CommandLine.arguments.dropFirst(2).map { URL(fileURLWithPath: $0) }

        // If Ramsha is already running in the menu bar, hand the files to it, so it can
        // queue them when the phone is offline and the Mac keeps one identity on the network.
        let me = ProcessInfo.processInfo.processIdentifier
        let resident = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains { $0.processIdentifier != me }
        if resident, !urls.isEmpty, let link = URL(string: "ramsha://share") {
            let pasteboard = NSPasteboard(name: AppDelegate.sharePasteboard)
            pasteboard.clearContents()
            pasteboard.writeObjects(urls as [NSURL])
            NSWorkspace.shared.open(link)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { NSApp.terminate(nil) }
            return
        }

        let sender = DirectSender(discovery: NetworkDiscovery())
        sender.store.target = SendTarget.current.savedDevice // "All" needs the menu bar app; this goes to My Phone
        sender.onFinish = { _ in NSApp.terminate(nil) }
        self.sender = sender
        sender.start(files: TransferFile.expand(urls: urls))
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

@main
enum RamshaEntry {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--my-phone" {
            let app = NSApplication.shared
            let delegate = PhoneShortcut()
            app.setActivationPolicy(.accessory)
            app.delegate = delegate
            withExtendedLifetime(delegate) { app.run() }
        } else {
            RamshaApp.main()
        }
    }
}
