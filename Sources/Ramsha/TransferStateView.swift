import SwiftUI
import AppKit

// MARK: - Transfer states

struct TransferStateView: View {
    @ObservedObject var store: RamshaStore

    var body: some View {
        VStack(spacing: 18) {
            content
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
    }

    private var targetName: String {
        (store.target ?? store.savedPhone)?.displayName ?? "your phone"
    }

    @ViewBuilder
    private var content: some View {
        switch store.transferState {
        case .idle:
            EmptyView()

        case .preparing:
            PreparingFiles().frame(height: 120)
            StateHeading(title: "Getting files ready…", detail: "Zipping folders and shrinking big photos and videos.")
            buttons { cancelButton }

        case .findingPhone:
            RadarRings(symbol: "smartphone").frame(height: 120)
            StateHeading(title: "Finding \(targetName)", detail: "Make sure LocalSend is open on your phone.")
            buttons { cancelButton }

        case .waitingTurn(let deviceName):
            RadarRings(symbol: "smartphone").frame(height: 120)
            StateHeading(title: "Next in line for \(deviceName)", detail: "It goes as soon as the send before it is done.")
            buttons { cancelButton }

        case .waitingForAcceptance(let deviceName):
            AcceptPhone().frame(height: 120)
            StateHeading(title: "Waiting for \(deviceName)",
                         detail: "Tap Accept on your phone. To skip this, turn on Quick Save in LocalSend.")
            buttons { cancelButton }

        case .pinRequired(let device):
            StatusBadge(symbol: "lock", glow: Brand.incoming, size: 88, glyph: Brand.accent).frame(height: 120)
            StateHeading(title: "Enter the PIN", detail: "Type the PIN set in LocalSend on that device.")
            PINBoxes(pin: $store.pinInput) { store.submitPIN(for: device) }
            buttons {
                cancelButton
                Button("Send") { store.submitPIN(for: device) }
                    .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(store.pinInput.trimmingCharacters(in: .whitespaces).isEmpty)
            }

        case .uploading(let deviceName, _, let total, let fileName, let sentBytes, let totalBytes):
            let fraction = store.transferState.uploadFraction ?? 0
            SendingRing(value: fraction).frame(height: 120)
            StateHeading(title: "Sending to \(deviceName)", detail: total > 1 ? "\(total) files" : fileName)
            VStack(spacing: 8) {
                GlowProgressBar(value: fraction)
                HStack {
                    Text(sentAmount(sentBytes, of: totalBytes))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(Brand.inkSoft)
                    Spacer()
                    Text("\(Int((fraction * 100).rounded()))%")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Sending, \(Int((fraction * 100).rounded())) percent")
            buttons { cancelButton }

        case .completed(let deviceName, let fileCount):
            DeliveredBadge().frame(height: 120)
            StateHeading(title: "Sent to \(deviceName)!",
                         detail: fileCount == 1 ? "Your file arrived. Check your phone." : "All \(fileCount) files arrived. Check your phone.")
            buttons {
                if !store.isPhoneShortcut {
                    Button("Send More") { store.clearFiles() }
                        .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                }
                Button("Done") {
                    if let onDone = store.onDone { onDone() } else { NSApp.keyWindow?.performClose(nil) }
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                .keyboardShortcut(.defaultAction)
            }

        case .queued(let deviceName):
            StatusBadge(symbol: "hourglass", glow: Brand.waiting, size: 88).frame(height: 120)
            StateHeading(title: "Will send when \(deviceName) is back",
                         detail: "It waits in the menu bar and goes by itself when LocalSend opens on your phone.")
            buttons {
                Button("Done") {
                    if let onDone = store.onDone { onDone() } else { store.clearFiles() }
                }
                .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                .keyboardShortcut(.defaultAction)
            }

        case .failed(let message):
            StatusBadge(symbol: "xmark", glow: Brand.failed, size: 88).frame(height: 120)
            StateHeading(title: "Couldn't send", detail: "Check these two things, then try again.")
                .help(message)
            VStack(spacing: 6) {
                checkRow("LocalSend is open on your phone")
                checkRow("Your phone and Mac are on the same Wi-Fi")
            }
            buttons {
                Button(store.isPhoneShortcut && store.savedPhone == nil ? "Choose Phone" : "Cancel") {
                    store.transferState = .idle
                }
                .buttonStyle(CapsuleButtonStyle(kind: .secondary))
                .keyboardShortcut(.cancelAction)
                Button("Try Again") { store.retry() }
                    .buttonStyle(CapsuleButtonStyle(kind: .primary, returnHint: true))
                    .keyboardShortcut(.defaultAction)
                    .disabled(store.files.isEmpty)
            }
        }
    }

    /// "7.7 MB of 12.4 MB": how much of what is really going (after shrinking) has been sent.
    private func sentAmount(_ sent: Int64, of total: Int64) -> String {
        guard total > 0 else { return "" }
        return "\(ByteCountFormatter.string(fromByteCount: sent, countStyle: .file)) of \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
    }

    private func checkRow(_ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Brand.inkSoft)
                .frame(width: 16)
            Text(text).font(.brandBody)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.fill))
    }

    private func buttons<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) { content() }
    }

    private var cancelButton: some View {
        Button("Cancel") { store.cancelTransfer() }
            .buttonStyle(CapsuleButtonStyle(kind: .secondary))
            .keyboardShortcut(.cancelAction)
    }
}

/// Three file cards, fanned: folders being zipped, photos being shrunk.
private struct PreparingFiles: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            card("folder").rotationEffect(.degrees(-12)).offset(x: 22, y: 36)
            card("photo").rotationEffect(.degrees(8)).offset(x: 52, y: 30)
            card("doc").rotationEffect(.degrees(-2)).offset(x: 37, y: 22)
        }
        .frame(width: 120, height: 120, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func card(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16))
            .foregroundColor(Brand.accent)
            .frame(width: 46, height: 58)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(light: 0xFBF1EB, dark: 0x3A2430)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Brand.edge))
            .shadow(color: .black.opacity(0.15), radius: 5, y: 4)
    }
}

/// A phone outline with LocalSend's green Accept button.
private struct AcceptPhone: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Brand.ink, lineWidth: 3)
            .frame(width: 64, height: 112)
            .overlay(alignment: .bottom) {
                Text("Accept")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(Brand.onWaiting)
                    .padding(.horizontal, 8)
                    .frame(height: 18)
                    .background(Capsule().fill(Brand.success))
                    .padding(.bottom, 16)
            }
            .accessibilityHidden(true)
    }
}

/// The app icon inside a coral ring that fills as the files go.
private struct SendingRing: View {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle().stroke(Brand.fillStrong, lineWidth: 6)
            Circle()
                .trim(from: 0, to: max(0.02, value))
                .stroke(Brand.brandLead, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: value)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 68, height: 68)
        }
        .frame(width: 104, height: 104)
        .frame(width: 120, height: 120)
        .accessibilityHidden(true)
    }
}

/// The PIN as boxes, one digit each. Typing goes to a hidden field.
private struct PINBoxes: View {
    @Binding var pin: String
    var onSubmit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let chars = Array(pin)
        let count = max(6, chars.count)
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Text(i < chars.count ? String(chars[i]) : "")
                    .font(.system(size: 22, weight: .bold))
                    .frame(width: 40, height: 48)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Brand.fill))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(focused && i == min(chars.count, count - 1) ? Brand.incoming : Brand.edge, lineWidth: 1.5))
            }
        }
        .background(
            TextField("PIN", text: $pin)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit(onSubmit)
                .opacity(0.01)
                .accessibilityLabel("PIN")
        )
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear { focused = true }
    }
}

/// The joy moment: a green check pops in and confetti bursts out.
private struct DeliveredBadge: View {
    @State private var popped = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ConfettiBurst()
            StatusBadge(symbol: "checkmark", glow: Brand.success, size: 88)
                .scaleEffect(popped || reduceMotion ? 1 : 0.4)
                .opacity(popped || reduceMotion ? 1 : 0)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { popped = true }
        }
    }
}
