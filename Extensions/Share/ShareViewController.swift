import AppKit
import UniformTypeIdentifiers

/// "Send to My Phone" in the macOS Share menu. It shows no UI: it puts the shared items on a
/// private pasteboard and asks Ramsha (via ramsha://share) to send them to My Phone.
@objc(ShareViewController)
final class ShareViewController: NSViewController {
    private static let pasteboardName = NSPasteboard.Name("app.tryramsha.ramsha.share")

    override var nibName: NSNib.Name? { nil }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        collect()
    }

    private func collect() {
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let group = DispatchGroup()
        let lock = NSLock()
        var fileURLs: [URL] = []
        var images: [Data] = []
        var texts: [String] = []

        func add<T>(_ value: T, to array: inout [T]) { lock.lock(); array.append(value); lock.unlock() }

        for item in items {
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier) { value, _ in
                        defer { group.leave() }
                        if let data = value as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                            add(url, to: &fileURLs)
                        } else if let url = value as? URL {
                            add(url, to: &fileURLs)
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier) { value, _ in
                        defer { group.leave() }
                        if let url = value as? URL {
                            add(url.absoluteString, to: &texts)
                        } else if let data = value as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                            add(url.absoluteString, to: &texts)
                        }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    group.enter()
                    provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                        defer { group.leave() }
                        if let data { add(data, to: &images) }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier) { value, _ in
                        defer { group.leave() }
                        if let text = value as? String {
                            add(text, to: &texts)
                        } else if let data = value as? Data, let text = String(data: data, encoding: .utf8) {
                            add(text, to: &texts)
                        }
                    }
                }
            }
        }

        group.notify(queue: .main) {
            let pasteboard = NSPasteboard(name: Self.pasteboardName)
            pasteboard.clearContents()
            if !fileURLs.isEmpty {
                pasteboard.writeObjects(fileURLs as [NSURL])
            } else if let image = images.first, let png = Self.png(from: image) {
                pasteboard.setData(png, forType: .png)
            } else if !texts.isEmpty {
                pasteboard.setString(texts.joined(separator: "\n"), forType: .string)
            }
            if let url = URL(string: "ramsha://share") {
                NSWorkspace.shared.open(url)
            }
            self.extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
        }
    }

    private static func png(from data: Data) -> Data? {
        guard let rep = NSBitmapImageRep(data: data) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
