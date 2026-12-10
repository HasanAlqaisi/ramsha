import SwiftUI
import AppKit
import Carbon

/// What macOS knows about the "Send to My Phone" Quick Action and its keyboard shortcut.
struct ShortcutStatus: Equatable {
    static let defaultKey = "^@p"
    static let serviceKey = "(null) - Send to My Phone - runWorkflowAsService"
    static let workflowURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Services/Send to My Phone.workflow")

    var isInstalled: Bool
    var isEnabled: Bool
    /// Modifier and key symbols, e.g. ["⌃", "⌥", "⌘", "S"]. Empty when the shortcut was removed.
    var keys: [String]

    static func current() -> ShortcutStatus {
        let installed = FileManager.default.fileExists(atPath: workflowURL.path)
        let all = CFPreferencesCopyAppValue("NSServicesStatus" as CFString, "pbs" as CFString) as? [String: Any]
        let entry = all?[serviceKey] as? [String: Any]
        let enabled = (entry?["enabled_context_menu"] as? Bool ?? true) || (entry?["enabled_services_menu"] as? Bool ?? true)
        let raw = entry?["key_equivalent"] as? String ?? defaultKey
        return ShortcutStatus(isInstalled: installed, isEnabled: enabled, keys: symbols(raw))
    }

    var displayText: String { keys.joined() }

    static func symbols(_ raw: String) -> [String] {
        var result: [String] = []
        for ch in raw {
            switch ch {
            case "^": result.append("⌃")
            case "~": result.append("⌥")
            case "$": result.append("⇧")
            case "@": result.append("⌘")
            default: result.append(String(ch).uppercased())
            }
        }
        // Show modifiers in Apple's standard order: ⌃ ⌥ ⇧ ⌘.
        let order = ["⌃", "⌥", "⇧", "⌘"]
        return result.sorted { (order.firstIndex(of: $0) ?? 9) < (order.firstIndex(of: $1) ?? 9) }
    }

    /// Sets the Finder shortcut, the same way Keyboard Settings → Services does.
    /// `raw` uses the Services format: ^ ⌃, ~ ⌥, $ ⇧, @ ⌘, then the key, e.g. "^@p".
    static func setKeys(_ raw: String) {
        var all = CFPreferencesCopyAppValue("NSServicesStatus" as CFString, "pbs" as CFString) as? [String: Any] ?? [:]
        var entry = all[serviceKey] as? [String: Any] ?? [:]
        entry["key_equivalent"] = raw
        entry["enabled_context_menu"] = true
        entry["enabled_services_menu"] = true
        all[serviceKey] = entry
        CFPreferencesSetAppValue("NSServicesStatus" as CFString, all as CFDictionary, "pbs" as CFString)
        CFPreferencesAppSynchronize("pbs" as CFString)
        // Tell the services daemon and running apps (Finder) to pick up the new keys.
        let pbs = Process()
        pbs.executableURL = URL(fileURLWithPath: "/System/Library/CoreServices/pbs")
        pbs.arguments = ["-update"]
        try? pbs.run()
        NSUpdateDynamicServices()
    }

    /// The Services form of a recorded combo, or nil if Services can't use that key (arrows, F-keys, Space…).
    static func raw(for combo: HotKeyShortcut.Combo) -> String? {
        guard combo.key.count == 1, combo.key.unicodeScalars.allSatisfy({ $0.isASCII && $0.value > 32 }) else { return nil }
        var raw = ""
        if combo.carbonModifiers & UInt32(controlKey) != 0 { raw += "^" }
        if combo.carbonModifiers & UInt32(optionKey) != 0 { raw += "~" }
        if combo.carbonModifiers & UInt32(shiftKey) != 0 { raw += "$" }
        if combo.carbonModifiers & UInt32(cmdKey) != 0 { raw += "@" }
        return raw + combo.key.lowercased()
    }
}

/// Sheet: every shortcut, each changeable right here.
struct ShortcutHelpView: View {
    var onClose: () -> Void
    @State private var shortcut = ShortcutStatus.current()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Send without opening Ramsha")
                .font(.system(size: 17, weight: .bold))
            Text("Select files in Finder, then press the shortcut. A small bubble shows progress and disappears when the files arrive.")
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)

            VStack(spacing: 0) {
                KeyRecorderRow(title: "Finder", detail: "Select files in Finder first",
                               keys: shortcut.keys, problem: finderProblem.map { ($0, nil) },
                               apply: changeFinderShortcut)
                ClipboardShortcutRow(shortcut: .clipboard, title: "Clipboard", detail: "Send your clipboard from any app")
                ClipboardShortcutRow(shortcut: .browserTab, title: "Browser tab", detail: "Send the page open in your browser")
            }
            .padding(.top, 12)

            HStack {
                Spacer()
                Button("Done", action: onClose)
                    .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .frame(width: RamshaMetrics.shortcutsSheetWidth)
        .sheetSurface()
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            shortcut = ShortcutStatus.current()
        }
    }

    /// Why the Finder shortcut won't work, if it won't.
    private var finderProblem: String? {
        if !shortcut.isInstalled { return "The Send to My Phone Quick Action is missing. Run scripts/install.sh again." }
        if !shortcut.isEnabled { return "Send to My Phone is turned off. Press Change… to turn it back on." }
        if shortcut.keys.isEmpty { return "No keys are set. Press Change… to add some." }
        return nil
    }

    /// Saves new Finder keys; returns why it couldn't.
    private func changeFinderShortcut(_ combo: HotKeyShortcut.Combo) -> String? {
        let keys = combo.symbols.joined()
        if let other = HotKeyShortcut.all.first(where: { $0.combo == combo }) {
            return "\(keys) is your \(other.name) shortcut. Choose different keys."
        }
        guard let raw = ShortcutStatus.raw(for: combo) else {
            return "Finder shortcuts need a letter, number or symbol key."
        }
        ShortcutStatus.setKeys(raw)
        shortcut = ShortcutStatus.current()
        return nil
    }
}

/// One shortcut: name and keys on top, what it does and a button under, a problem box if it can't work.
private struct ShortcutRow<Keys: View, Action: View>: View {
    let title: String
    let detail: String
    /// A problem and, optionally, what to do about it.
    var problem: (String, String?)? = nil
    @ViewBuilder var keys: () -> Keys
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.brandBodyStrong)
                Spacer(minLength: 8)
                keys()
            }
            .frame(height: 26)
            HStack {
                Text(detail).font(.brandDetail).foregroundColor(Brand.inkSoft)
                Spacer(minLength: 8)
                action().buttonStyle(CapsuleButtonStyle(kind: .secondary, height: 24))
            }
            .frame(height: 24)
            if let problem {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(Brand.failed)
                            .frame(width: 14, height: 14)
                        Text(problem.0)
                            .font(.system(size: 11, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let fix = problem.1 {
                        Text(fix)
                            .font(.brandCaption)
                            .foregroundColor(Brand.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 20)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .groupSurface(cornerRadius: 10, tint: Brand.failed)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 12)
        .overlay(alignment: .top) { Rectangle().fill(Brand.separator).frame(height: 1) }
    }
}

/// A Ramsha shortcut (clipboard, browser tab) with a recorder to change it.
struct ClipboardShortcutRow: View {
    @ObservedObject var shortcut: HotKeyShortcut
    let title: String
    let detail: String

    var body: some View {
        KeyRecorderRow(title: title, detail: detail, keys: shortcut.combo.symbols,
                       problem: shortcut.isActive ? nil : ("This shortcut couldn't be turned on. Choose different keys.", nil)) { combo in
            let keys = combo.symbols.joined()
            if combo.symbols == ShortcutStatus.current().keys {
                return "\(keys) is your Finder shortcut. Choose different keys."
            }
            if let other = HotKeyShortcut.all.first(where: { $0 !== shortcut && $0.combo == combo }) {
                return "\(keys) is your \(other.name) shortcut. Choose different keys."
            }
            return shortcut.change(to: combo) ? nil : "macOS wouldn't accept \(keys). Try different keys."
        }
    }
}

/// A shortcut row whose Change… button records the next key press.
private struct KeyRecorderRow: View {
    let title: String
    let detail: String
    let keys: [String]
    var problem: (String, String?)?
    /// Tries the recorded keys; returns why they couldn't be used.
    let apply: (HotKeyShortcut.Combo) -> String?
    @State private var recording = false
    @State private var message: String?
    @State private var monitor: Any?

    var body: some View {
        ShortcutRow(title: title, detail: detail, problem: shownProblem) {
            if recording {
                Text("Press new keys…")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Brand.accent)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Brand.incoming.opacity(0.1)))
                    .overlay(Capsule().strokeBorder(Brand.incoming, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            } else if keys.isEmpty {
                Text("None").font(.brandDetail).foregroundColor(Brand.inkSoft)
            } else {
                GlassKeyCaps(keys: keys)
            }
        } action: {
            Button(recording ? "Cancel" : "Change…") { recording ? stop() : start() }
        }
        .onDisappear { stop() }
    }

    private var shownProblem: (String, String?)? {
        if let problem { return (problem.0, message ?? problem.1) }
        return message.map { ($0, nil) }
    }

    private func start() {
        message = nil
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc
                stop()
                return nil
            }
            guard let combo = HotKeyShortcut.combo(from: event) else {
                message = "Include ⌃ or ⌥, so it doesn't replace app shortcuts like ⌘S."
                return nil
            }
            message = apply(combo)
            stop()
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
    }
}

/// Small floating capsule shown while the shortcut sends, so there's feedback without a window.
/// One line: what's happening, and while sending, how far along.
struct SendHUDView: View {
    @ObservedObject var store: RamshaStore
    var onCancel: (() -> Void)? = nil
    var onHoverChange: (Bool) -> Void = { _ in }
    @State private var cancelHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: RamshaMetrics.bubbleRadius, style: .continuous)
        HStack(spacing: 10) {
            icon
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(title)
                        .font(.brandBodyStrong)
                        .foregroundColor(Brand.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let fraction = uploadFraction {
                        Spacer(minLength: 4)
                        Text("\(Int((fraction * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold).monospacedDigit())
                            .foregroundColor(Brand.inkSoft)
                    }
                }
                if let fraction = uploadFraction {
                    GlowProgressBar(value: fraction)
                }
            }
            Spacer(minLength: 0)
            if canCancel, let onCancel {
                Button(action: onCancel) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(cancelHovered ? Brand.ink : Brand.inkSoft)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(cancelHovered ? Brand.fillStrong : Brand.fill))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { cancelHovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: cancelHovered)
                .help("Cancel send")
                .accessibilityLabel("Cancel send")
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 12)
        .frame(width: RamshaMetrics.sendBubbleWidth, height: 52, alignment: .leading)
        .background(WindowGlassBackground(cornerRadius: RamshaMetrics.bubbleRadius))
        .background(PanelHoverTracker(onHoverChange: onHoverChange))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Brand.edge, lineWidth: 1).allowsHitTesting(false))
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .help(failureMessage ?? "")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(failureMessage.map { "\(title). \($0)" } ?? title)
    }

    private var canCancel: Bool {
        switch store.transferState {
        case .findingPhone, .preparing, .waitingForAcceptance, .uploading:
            return true
        default:
            return false
        }
    }

    /// The whole send, across all its files.
    private var uploadFraction: Double? {
        guard case .uploading(_, let index, let total, _, let progress) = store.transferState else { return nil }
        guard total > 0 else { return progress }
        return min(max((Double(index - 1) + progress) / Double(total), 0), 1)
    }

    private var failureMessage: String? {
        if case .failed(let message) = store.transferState { return message }
        return nil
    }

    @ViewBuilder
    private var icon: some View {
        Group {
            switch store.transferState {
            case .completed:
                Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.success)
            case .queued:
                Image(systemName: "hourglass").font(.system(size: 13, weight: .medium)).foregroundColor(Brand.waiting)
            case .failed:
                Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundColor(Brand.failed)
            case .uploading:
                Image(nsImage: MenuBarGlyph.idle)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 20, height: 20)
                    .foregroundColor(Brand.brandLead)
            case .waitingForAcceptance:
                Image(systemName: "smartphone").font(.system(size: 15)).foregroundColor(Brand.inkSoft)
            case .pinRequired:
                Image(systemName: "lock").font(.system(size: 14)).foregroundColor(Brand.inkSoft)
            default:
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 32, height: 32)
        .background(Circle().fill(Brand.fillStrong))
        .accessibilityHidden(true)
    }

    private var title: String {
        let name = (store.target ?? store.savedPhone)?.displayName ?? "your phone"
        switch store.transferState {
        case .completed(let device, let count): return count == 1 ? "Sent to \(device)" : "Sent \(count) files to \(device)"
        case .queued(let device): return "Will send when \(device) is back"
        case .uploading(let device, _, _, _, _): return "Sending to \(device)…"
        case .preparing: return "Getting files ready…"
        case .waitingForAcceptance: return "Tap Accept on your phone."
        case .pinRequired: return "Enter the PIN in Ramsha."
        case .failed: return "Couldn't send"
        default: return "Finding \(name)…"
        }
    }
}
