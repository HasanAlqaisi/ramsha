import AppKit
import Foundation

// MARK: - Settings shared by several features

enum Settings {
    /// Files from your own saved devices are saved without asking.
    static let autoAcceptKey = "Ramsha.autoAcceptMine"
    /// Text from your own saved devices goes straight onto the clipboard.
    static let autoCopyKey = "Ramsha.autoCopyText"
    /// Folders are sent as one .zip file.
    static let zipFoldersKey = "Ramsha.zipFolders"
    /// Legacy "send to all devices" switch, now mirrored from `SendTarget` (read once to migrate).
    static let sendToAllKey = "Ramsha.sendToAllDevices"

    static func flag(_ key: String, default value: Bool = true) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            autoAcceptKey: true, autoCopyKey: true, zipFoldersKey: true, sendToAllKey: false
        ])
    }
}

// MARK: - Received files (phone → Mac)

/// The last few transfers received, for the "Received" list in the menu bar.
@MainActor
final class ReceivedFiles: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let paths: [String]
        let sender: String
        let date: Date

        var urls: [URL] { paths.map { URL(fileURLWithPath: $0) } }
        var existingURLs: [URL] { urls.filter { FileManager.default.fileExists(atPath: $0.path) } }
        var title: String { paths.count == 1 ? (paths[0] as NSString).lastPathComponent : "\(paths.count) files" }
    }

    static let shared = ReceivedFiles()
    private static let key = "Ramsha.receivedFiles"
    @Published private(set) var entries: [Entry] = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = saved
        }
    }

    func record(_ urls: [URL], from sender: String) {
        guard !urls.isEmpty else { return }
        entries.insert(Entry(id: UUID(), paths: urls.map(\.path), sender: sender, date: Date()), at: 0)
        entries = Array(entries.prefix(8))
        save()
    }

    func clear() {
        entries = []
        save()
    }

    func showInFinder(_ entry: Entry) {
        let urls = entry.existingURLs
        if urls.isEmpty {
            NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
        } else {
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }
}

// MARK: - Zipping folders

/// Turns each folder being sent into one .zip: faster, and one Accept on the phone instead of hundreds.
enum FolderZipper {
    static var isEnabled: Bool { Settings.flag(Settings.zipFoldersKey) }

    /// Files whose name starts with a folder ("Photos/a.jpg"), grouped by that folder.
    private static func folders(in files: [TransferFile]) -> [String: [TransferFile]] {
        Dictionary(grouping: files.filter { $0.preview == nil && $0.fileName.contains("/") }) {
            String($0.fileName.split(separator: "/", maxSplits: 1)[0])
        }.filter { $0.value.count > 1 }
    }

    static func needsWork(_ files: [TransferFile]) -> Bool { !folders(in: files).isEmpty }

    static func process(_ files: [TransferFile]) async -> [TransferFile] {
        let groups = folders(in: files)
        var zipped: [String: TransferFile] = [:]
        for (name, members) in groups {
            guard let root = folderURL(for: members[0]), let zip = await self.zip(root, name: name) else { continue }
            zipped[name] = zip
        }
        // Keep the original order; each zipped folder takes the place of its first file.
        var result: [TransferFile] = []
        var added = Set<String>()
        for file in files {
            let top = file.fileName.contains("/") ? String(file.fileName.split(separator: "/", maxSplits: 1)[0]) : nil
            if let top, let zip = zipped[top] {
                if added.insert(top).inserted { result.append(zip) }
            } else {
                result.append(file)
            }
        }
        return result
    }

    /// ".../Photos/2024/a.jpg" named "Photos/2024/a.jpg" → ".../Photos".
    private static func folderURL(for file: TransferFile) -> URL? {
        var url = file.url
        for _ in 1..<file.fileName.split(separator: "/").count { url.deleteLastPathComponent() }
        return url.lastPathComponent == file.fileName.split(separator: "/")[0].description ? url : nil
    }

    private static func zip(_ folder: URL, name: String) async -> TransferFile? {
        let workFolder = MediaShrinker.shrunkRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: workFolder, withIntermediateDirectories: true)
        let output = workFolder.appendingPathComponent(name + ".zip")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = folder.deletingLastPathComponent()
        // -r folders, -q quiet, -X no extra Mac attributes; skip hidden files like .DS_Store.
        process.arguments = ["-rqX", output.path, name, "-x", "*/.*"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished: Bool = await withCheckedContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus == 0) }
            do { try process.run() } catch { continuation.resume(returning: false) }
        }
        guard finished, let file = try? TransferFile(url: output) else {
            try? FileManager.default.removeItem(at: workFolder)
            return nil
        }
        return file
    }
}

// MARK: - Current browser tab

enum BrowserTab {
    private static let safari = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    private static let chromium = ["com.google.Chrome", "com.google.Chrome.beta", "com.brave.Browser",
                                   "com.microsoft.edgemac", "company.thebrowser.Browser", "com.vivaldi.Vivaldi",
                                   "com.operasoftware.Opera"]
    /// Firefox and browsers built on it (Zen, LibreWolf, Waterfox) can't be asked for their tabs.
    private static let firefoxFamily = ["org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
                                        "app.zen-browser.zen", "io.gitlab.librewolf-community", "net.waterfox.waterfox"]
    private static func isBrowser(_ id: String) -> Bool {
        safari.contains(id) || chromium.contains(id) || firefoxFamily.contains(id)
    }

    /// The browser used last, so the menu bar item works even though clicking it activates Ramsha.
    @MainActor private static var lastBrowser: NSRunningApplication?
    @MainActor private static var observer: NSObjectProtocol?

    @MainActor static func startTracking() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let id = app?.bundleIdentifier, isBrowser(id) { lastBrowser = app }
            }
        }
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
           isBrowser(id) { lastBrowser = front }
    }

    enum Failure: Error {
        case noBrowser, firefox(String), notAllowed(String), noPage(String)

        var message: String {
            switch self {
            case .noBrowser: return "Open a page in Safari, Chrome, Edge, Brave or Arc, then try again."
            case .firefox(let name): return "\(name) doesn't let other apps read its tabs. Press ⌘L then ⌘C to copy the address, then press ⌃⌘V to send your clipboard."
            case .notAllowed(let name): return "Ramsha isn't allowed to read \(name)'s tabs. Turn it on in System Settings → Privacy & Security → Automation → Ramsha."
            case .noPage(let name): return "\(name) has no page open."
            }
        }
    }

    /// The address of the page in front, from the browser in front (or the last one used).
    @MainActor static func currentURL() async -> Result<String, Failure> {
        let front = NSWorkspace.shared.frontmostApplication
        let app: NSRunningApplication?
        if let id = front?.bundleIdentifier, isBrowser(id) {
            app = front
        } else {
            app = lastBrowser?.isTerminated == false ? lastBrowser : nil
        }
        guard let app, let id = app.bundleIdentifier else { return .failure(.noBrowser) }
        let name = app.localizedName ?? "The browser"
        if firefoxFamily.contains(id) { return .failure(.firefox(name)) }
        let source = safari.contains(id)
            ? "tell application id \"\(id)\" to return URL of front document"
            : "tell application id \"\(id)\" to return URL of active tab of front window"

        return await Task.detached { () -> Result<String, Failure> in
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            if let code = error?[NSAppleScript.errorNumber] as? Int {
                return .failure(code == -1743 ? .notAllowed(name) : .noPage(name))
            }
            guard let url = result?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !url.isEmpty,
                  url != "missing value", !url.hasPrefix("favorites://") else { return .failure(.noPage(name)) }
            return .success(url)
        }.value
    }
}

// MARK: - Services menu: "Send Text to My Phone"

/// Right-click selected text in any app → Services → Send Text to My Phone.
final class TextServiceProvider: NSObject {
    var onText: ((String) -> Void)?

    @objc func sendText(_ pasteboard: NSPasteboard, userData: String?,
                        error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            error.pointee = "No text was selected." as NSString
            return
        }
        DispatchQueue.main.async { self.onText?(text) }
    }
}

// MARK: - LocalSend on this Mac

/// Ramsha does LocalSend's job on the Mac. If the LocalSend app is also open here, the phone sees
/// two Macs and may send to the wrong one, so we point that out.
@MainActor
final class LocalSendOnMac: ObservableObject {
    static let bundleID = "org.localsend.localsendApp"
    @Published private(set) var isRunning = false
    private var observers: [NSObjectProtocol] = []

    init() {
        update()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.update() }
            })
        }
    }

    func quit() {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).forEach { $0.terminate() }
    }

    private func update() {
        isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty
    }
}
