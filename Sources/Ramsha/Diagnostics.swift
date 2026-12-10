import AppKit
import OSLog

/// Ramsha's log, by area. Read it live with:
///   log stream --predicate 'subsystem == "app.tryramsha.ramsha"' --info
/// Names, addresses and file names are logged as private, so they show as <private> in reports.
enum Log {
    static let subsystem = "app.tryramsha.ramsha"
    static let app = Logger(subsystem: subsystem, category: "app")
    static let send = Logger(subsystem: subsystem, category: "send")
    static let receive = Logger(subsystem: subsystem, category: "receive")
    static let discovery = Logger(subsystem: subsystem, category: "discovery")
    static let pairing = Logger(subsystem: subsystem, category: "pairing")
    static let queue = Logger(subsystem: subsystem, category: "queue")
    static let updates = Logger(subsystem: subsystem, category: "updates")

    /// Just the case of a state enum ("failed", "uploading"), safe to log publicly; the details
    /// (names, messages with addresses) are logged separately as private.
    static func caseName(_ value: Any) -> String {
        String(String(describing: value).prefix { $0 != "(" })
    }
}

/// What "Report a Problem…" collects: versions, a few settings, and Ramsha's own log since it started.
enum Diagnostics {
    static let issuesURL = URL(string: "https://github.com/HasanAlqaisi/ramsha/issues/new")!
    /// Browsers and GitHub cut off very long links, so the issue body stays under this many characters.
    private static let maxIssueBody = 6000

    struct Context {
        var savedDevices: Int
        var hasMyPhone: Bool
        var devicesOnNetwork: Int
        var waitingSends: Int
        var receiving: Bool
    }

    static func summary(_ context: Context) -> String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var arch = "unknown"
        #if arch(arm64)
        arch = "Apple silicon"
        #elseif arch(x86_64)
        arch = "Intel"
        #endif
        return """
        Ramsha \(Updates.versionString)
        macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(arch)
        My Phone saved: \(context.hasMyPhone ? "yes" : "no"), saved devices: \(context.savedDevices)
        Devices on the network now: \(context.devicesOnNetwork)
        Waiting sends: \(context.waitingSends)
        Receiving from phone: \(context.receiving ? "on" : "off")
        """
    }

    /// Ramsha's log lines since it started. Runs off the main thread; reading the log takes a moment.
    static func recentLog(limit: Int = 200) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return [] }
            let predicate = NSPredicate(format: "subsystem == %@", Log.subsystem)
            guard let entries = try? store.getEntries(matching: predicate) else { return [] }
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm:ss"
            var lines: [String] = []
            for case let entry as OSLogEntryLog in entries {
                let level: String
                switch entry.level {
                case .error, .fault: level = "ERROR "
                default: level = ""
                }
                lines.append("\(formatter.string(from: entry.date)) [\(entry.category)] \(level)\(entry.composedMessage)")
            }
            return Array(lines.suffix(limit))
        }.value
    }

    static func report(description: String, summary: String, log: [String]) -> String {
        let what = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        **What happened**
        \(what.isEmpty ? "(please describe what you did and what went wrong)" : what)

        **System**
        ```
        \(summary)
        ```

        **Log since Ramsha started**
        ```
        \(log.isEmpty ? "(empty)" : log.joined(separator: "\n"))
        ```
        """
    }

    /// Opens a new GitHub issue with the report filled in. Drops the oldest log lines to fit in a link.
    static func openIssue(description: String, summary: String, log: [String]) {
        var lines = log
        var body = report(description: description, summary: summary, log: lines)
        while body.count > maxIssueBody, !lines.isEmpty {
            lines.removeFirst(min(10, lines.count))
            body = report(description: description, summary: summary, log: lines)
        }
        let firstLine = description.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let title = firstLine.isEmpty ? "Problem report" : String(firstLine.prefix(80))
        var components = URLComponents(url: issuesURL, resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "body", value: body)]
        if let url = components.url { NSWorkspace.shared.open(url) }
    }
}
