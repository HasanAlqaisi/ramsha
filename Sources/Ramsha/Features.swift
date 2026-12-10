import AppKit
import AVFoundation
import Carbon
import ImageIO
import UniformTypeIdentifiers

// MARK: - Recent sends

/// The last few things sent, for "Send Again" in the menu bar.
@MainActor
final class RecentSends: ObservableObject {
    struct Entry: Codable, Identifiable, Equatable {
        let id: UUID
        let files: [SendQueue.Item.File]
        let deviceName: String
        let deviceFingerprint: String
        let date: Date

        var title: String {
            if files.count == 1, let file = files.first {
                if let preview = file.preview { return "“\(preview.prefix(40))”" }
                return (file.path as NSString).lastPathComponent
            }
            return "\(files.count) files"
        }

        var transferFiles: [TransferFile] {
            files.compactMap { item in
                guard var file = try? TransferFile(url: URL(fileURLWithPath: item.path)) else { return nil }
                file.preview = item.preview
                return file
            }
        }
    }

    static let shared = RecentSends()
    private static let key = "Ramsha.recentSends"
    @Published private(set) var entries: [Entry] = []

    private init() { reload() }

    func reload() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode([Entry].self, from: data) else { entries = []; return }
        entries = saved
    }

    func record(_ files: [TransferFile], to device: LocalSendDevice) {
        reload()
        let entry = Entry(id: UUID(), files: files.map { .init(path: $0.url.path, preview: $0.preview) },
                          deviceName: device.alias, deviceFingerprint: device.fingerprint.uppercased(), date: Date())
        entries.insert(entry, at: 0)
        entries = Array(entries.prefix(8))
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: Self.key)
    }

    func clear() {
        entries = []
        UserDefaults.standard.removeObject(forKey: Self.key)
    }
}

// MARK: - Shrinking photos and videos

enum MediaShrinker {
    static let preferenceKey = "Ramsha.shrinkMedia"
    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: preferenceKey) }

    private static let maxImageSide: CGFloat = 2560
    private static let imageThreshold: Int64 = 2_500_000
    private static let videoThreshold: Int64 = 30_000_000

    /// Returns files to send: big photos become JPEGs at most 2560 px, big videos become 720p MP4s.
    /// Anything that can't be made smaller is sent as it is.
    static func process(_ files: [TransferFile]) async -> [TransferFile] {
        var result: [TransferFile] = []
        for file in files {
            result.append(await shrink(file) ?? file)
        }
        return result
    }

    static func needsWork(_ files: [TransferFile]) -> Bool {
        files.contains { kind(of: $0) != nil && $0.size > threshold(for: $0) }
    }

    private enum Kind { case image, video }

    private static func kind(of file: TransferFile) -> Kind? {
        guard file.preview == nil, let type = UTType(filenameExtension: file.url.pathExtension) else { return nil }
        if type.conforms(to: .image), !type.conforms(to: .gif), !type.conforms(to: .svg) { return .image }
        if type.conforms(to: .movie) { return .video }
        return nil
    }

    private static func threshold(for file: TransferFile) -> Int64 {
        kind(of: file) == .video ? videoThreshold : imageThreshold
    }

    private static func shrink(_ file: TransferFile) async -> TransferFile? {
        guard let kind = kind(of: file), file.size > threshold(for: file) else { return nil }
        let base = file.url.deletingPathExtension().lastPathComponent
        let folder = shrunkRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output: URL?
        switch kind {
        case .image: output = shrinkImage(file.url, in: folder, base: base)
        case .video: output = await shrinkVideo(file.url, to: folder.appendingPathComponent(base + ".mp4"))
        }
        guard let output, let small = try? TransferFile(url: output), small.size < file.size else {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        // Keep the folder structure of the original name.
        let directory = (file.fileName as NSString).deletingLastPathComponent
        let name = directory.isEmpty ? output.lastPathComponent : directory + "/" + output.lastPathComponent
        return try? TransferFile(url: output, relativeName: name)
    }

    /// Resizes a photo. Keeps its details (date taken, location, camera) and, if it has
    /// see-through areas, keeps them by saving as PNG instead of JPEG.
    private static func shrinkImage(_ input: URL, in folder: URL, base: String) -> URL? {
        guard let source = CGImageSourceCreateWithURL(input as CFURL, nil) else { return nil }
        let original = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, // applies the photo's rotation to the pixels
            kCGImageSourceThumbnailMaxPixelSize: maxImageSide
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }

        let keepsTransparency = (original[kCGImagePropertyHasAlpha] as? Bool ?? false) && hasTransparentPixels(image)
        let type = keepsTransparency ? UTType.png : UTType.jpeg
        let output = folder.appendingPathComponent(base + (keepsTransparency ? ".png" : ".jpg"))
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, type.identifier as CFString, 1, nil)
        else { return nil }

        var properties = original
        // The rotation is already applied, and the size changed.
        properties[kCGImagePropertyOrientation] = 1
        properties[kCGImagePropertyPixelWidth] = nil
        properties[kCGImagePropertyPixelHeight] = nil
        if var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            tiff[kCGImagePropertyTIFFOrientation] = 1
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            exif[kCGImagePropertyExifPixelXDimension] = image.width
            exif[kCGImagePropertyExifPixelYDimension] = image.height
            properties[kCGImagePropertyExifDictionary] = exif
        }
        if !keepsTransparency { properties[kCGImageDestinationLossyCompressionQuality] = 0.82 }

        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output : nil
    }

    /// Many PNGs (like screenshots) have a transparency channel that's fully opaque. Only real
    /// see-through pixels should stop a photo from becoming a JPEG.
    private static func hasTransparentPixels(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: break
        }
        // Check a small copy: fast, and enough to spot transparent areas.
        let side = 256
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                          bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.clear(CGRect(x: 0, y: 0, width: side, height: side))
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return true }
        return stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] < 250 }
    }

    // MARK: Cleaning up

    /// Temporary copies made before sending (smaller photos, zipped folders). Deleted after each send.
    static var shrunkRoot: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Ramsha/shrunk", isDirectory: true)
    }

    /// Deletes the smaller copies made for one send. Originals are never touched.
    static func discard(_ files: [TransferFile]) {
        let root = shrunkRoot.standardizedFileURL.path + "/"
        for file in files where file.url.standardizedFileURL.path.hasPrefix(root) {
            try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
        }
    }

    /// Removes copies left behind if Ramsha quit mid-send. Skips recent ones that may still be in use.
    static func removeLeftovers() {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: shrunkRoot, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for folder in folders {
            let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if (date ?? .distantPast) < cutoff { try? fm.removeItem(at: folder) }
        }
    }

    private static func shrinkVideo(_ input: URL, to output: URL) async -> URL? {
        let asset = AVURLAsset(url: input)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else { return nil }
        session.outputURL = output
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        await session.export()
        return session.status == .completed ? output : nil
    }
}

// MARK: - Global shortcuts (user-configurable)

/// A global hotkey the user can change: "Send Clipboard" and "Send Browser Tab".
@MainActor
final class HotKeyShortcut: ObservableObject {
    struct Combo: Codable, Equatable {
        var keyCode: UInt32
        var carbonModifiers: UInt32
        var key: String

        var symbols: [String] {
            var result: [String] = []
            if carbonModifiers & UInt32(controlKey) != 0 { result.append("⌃") }
            if carbonModifiers & UInt32(optionKey) != 0 { result.append("⌥") }
            if carbonModifiers & UInt32(shiftKey) != 0 { result.append("⇧") }
            if carbonModifiers & UInt32(cmdKey) != 0 { result.append("⌘") }
            result.append(key)
            return result
        }
    }

    static let clipboard = HotKeyShortcut(id: 1, name: "Clipboard", storageKey: "Ramsha.clipboardShortcut",
        standard: Combo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(controlKey | cmdKey), key: "V"))
    static let browserTab = HotKeyShortcut(id: 2, name: "Browser tab", storageKey: "Ramsha.browserTabShortcut",
        standard: Combo(keyCode: UInt32(kVK_ANSI_L), carbonModifiers: UInt32(controlKey | cmdKey), key: "L"))
    static var all: [HotKeyShortcut] { [clipboard, browserTab] }

    let id: UInt32
    /// As shown in the shortcuts sheet, e.g. "Clipboard".
    let name: String
    private let storageKey: String
    @Published private(set) var combo: Combo
    @Published private(set) var isActive = false
    var handler: (() -> Void)?
    private var hotKey: GlobalHotKey?

    private init(id: UInt32, name: String, storageKey: String, standard: Combo) {
        self.id = id
        self.name = name
        self.storageKey = storageKey
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(Combo.self, from: data) {
            combo = saved
        } else {
            combo = standard
        }
    }

    /// Registers the saved shortcut. Returns false if macOS refuses it.
    @discardableResult
    func register() -> Bool {
        hotKey = nil
        hotKey = GlobalHotKey(keyCode: combo.keyCode, modifiers: combo.carbonModifiers, id: id) { [weak self] in
            self?.handler?()
        }
        isActive = hotKey != nil
        return isActive
    }

    /// Tries a new shortcut; keeps the old one if the new one can't be turned on.
    func change(to newCombo: Combo) -> Bool {
        let old = combo
        combo = newCombo
        if register() {
            UserDefaults.standard.set(try? JSONEncoder().encode(newCombo), forKey: storageKey)
            return true
        }
        combo = old
        register()
        return false
    }

    /// Builds a combo from a key press. Needs ⌃ or ⌥: global shortcuts override app shortcuts,
    /// so ⌘-only keys (like ⌘S) would break those apps.
    static func combo(from event: NSEvent) -> Combo? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard flags.contains(.control) || flags.contains(.option) else { return nil }
        var modifiers: UInt32 = 0
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        let key = keyName(event)
        guard !key.isEmpty else { return nil }
        return Combo(keyCode: UInt32(event.keyCode), carbonModifiers: modifiers, key: key)
    }

    private static func keyName(_ event: NSEvent) -> String {
        let special: [UInt16: String] = [UInt16(kVK_Space): "Space", UInt16(kVK_Return): "↩", UInt16(kVK_Tab): "⇥",
                                         UInt16(kVK_Delete): "⌫", UInt16(kVK_Escape): "",
                                         UInt16(kVK_LeftArrow): "←", UInt16(kVK_RightArrow): "→",
                                         UInt16(kVK_UpArrow): "↑", UInt16(kVK_DownArrow): "↓"]
        if let name = special[event.keyCode] { return name }
        if let fKey = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12]
            .firstIndex(of: Int(event.keyCode)) {
            return "F\(fKey + 1)"
        }
        // The key itself, not what ⇧ makes of it (1, not !).
        return (event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers ?? "").uppercased()
    }
}
