import SwiftUI
import AppKit

/// "Report a Problem…": the user describes what happened, sees exactly what gets attached,
/// and Ramsha opens a pre-filled GitHub issue they can still edit before posting.
struct ReportProblemView: View {
    let summary: String
    var onClose: () -> Void

    @State private var description = ""
    @State private var log: [String] = []
    @State private var loadingLog = true
    @State private var copied = false
    @FocusState private var editing: Bool

    static let size = RamshaMetrics.reportSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Report a Problem")
                .font(.system(size: 24, weight: .bold))
                .tracking(-0.24)
            Text("Say what went wrong. Ramsha adds the details below and opens a new issue on GitHub, which you can check before posting.")
                .font(.system(size: 13))
                .foregroundColor(Brand.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)

            label("What happened?").padding(.top, 16)
            ZStack(alignment: .topLeading) {
                if description.isEmpty {
                    Text("For example: I pressed ⌃⌘P in Finder and nothing arrived on my phone.")
                        .font(.system(size: 13))
                        .foregroundColor(Brand.inkTertiary)
                        .padding(.horizontal, 5)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $description)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .focused($editing)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 10)
            .frame(height: 96)
            .background(box(highlighted: editing))

            label("Included with your report").padding(.top, 14)
            ScrollView {
                Text(attached)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(Brand.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            }
            .frame(maxHeight: .infinity)
            .background(box(highlighted: false))
            Label("Device names, addresses and file names are left out and show as <private>.", systemImage: "lock")
                .font(.brandCaption)
                .foregroundColor(Brand.inkSoft)
                .padding(.top, 8)

            HStack(spacing: 8) {
                Button(copied ? "Copied" : "Copy Report") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(Diagnostics.report(description: description, summary: summary, log: log), forType: .string)
                    copied = true
                }
                .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                Spacer()
                Button("Cancel", action: onClose)
                    .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                    .keyboardShortcut(.cancelAction)
                Button("Open GitHub Issue") {
                    Diagnostics.openIssue(description: description, summary: summary, log: log)
                    onClose()
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                .keyboardShortcut(.defaultAction)
                .disabled(loadingLog)
            }
            .padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 20)
        // The title bar (28) sits above this, inside the window's 584.
        .frame(width: Self.size.width, height: Self.size.height - 28)
        .background(WindowGlassBackground(dense: true))
        .foregroundColor(Brand.ink)
        .tint(Brand.accent)
        .task {
            editing = true
            Log.app.info("preparing a problem report")
            log = await Diagnostics.recentLog()
            loadingLog = false
        }
    }

    private var attached: String {
        let logText = loadingLog ? "Reading Ramsha's log…" : (log.isEmpty ? "(no log entries yet)" : log.joined(separator: "\n"))
        return summary + "\n\n" + logText
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(Brand.inkSoft)
            .padding(.leading, 2)
            .padding(.bottom, 6)
    }

    private func box(highlighted: Bool) -> some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Brand.fill)
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(highlighted ? Brand.incoming : Brand.edge, lineWidth: highlighted ? 1.5 : 1)
            )
    }
}
