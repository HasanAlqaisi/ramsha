import Foundation
import AppKit
import Combine

/// Sends that are waiting for My Phone to come back online. Kept across restarts.
@MainActor
final class SendQueue: ObservableObject {
    struct Item: Codable, Identifiable, Equatable {
        struct File: Codable, Equatable {
            let path: String
            let preview: String?
        }
        let id: UUID
        let files: [File]
        let created: Date
        /// The saved device it's for; nil means My Phone (whichever device is the default).
        var deviceFingerprint: String? = nil

        var title: String {
            if files.count == 1, let file = files.first {
                if let preview = file.preview { return "“\(preview.prefix(40))”" }
                return (file.path as NSString).lastPathComponent
            }
            return "\(files.count) files"
        }

        /// Rebuilds files to send, dropping any that no longer exist.
        var transferFiles: [TransferFile] {
            files.compactMap { item in
                guard var file = try? TransferFile(url: URL(fileURLWithPath: item.path)) else { return nil }
                file.preview = item.preview
                return file
            }
        }
    }

    @Published private(set) var items: [Item] = []
    private static let key = "Ramsha.pendingSends"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = saved.filter { !$0.transferFiles.isEmpty }
        }
    }

    func add(_ files: [TransferFile], for deviceFingerprint: String? = nil) {
        guard !files.isEmpty else { return }
        items.append(Item(id: UUID(),
                          files: files.map { .init(path: $0.url.path, preview: $0.preview) },
                          created: Date(), deviceFingerprint: deviceFingerprint))
        Log.queue.info("waiting to send \(files.count, privacy: .public) item(s); \(self.items.count, privacy: .public) waiting")
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        Log.queue.info("removed a waiting send; \(self.items.count, privacy: .public) waiting")
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: Self.key)
    }
}
