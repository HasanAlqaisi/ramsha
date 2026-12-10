import SwiftUI
import AppKit
import AVFoundation

/// The feature tour: one straight path. A cover, then every feature as its own step with a
/// large demo clip. Next always moves forward; the bar at the top shows where you are and
/// lets you jump. Opens in its own window (AppDelegate.showTour) after the first phone is
/// saved, and from the gear menu or Settings anytime.
struct WelcomeTour: View {
    static let seenKey = "Ramsha.didSeeWelcome"
    static let size = CGSize(width: 720, height: 632)
    /// The clips are 16:9; the stage spans the window minus its margins.
    private static let stageSize = CGSize(width: 680, height: 383)

    var onFinish: () -> Void

    /// 0 is the cover; 1... are the features in order.
    @State private var step = 0
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var clipboardKeys = HotKeyShortcut.clipboard
    @ObservedObject private var tabKeys = HotKeyShortcut.browserTab

    // MARK: Content

    fileprivate struct Feature: Identifiable {
        var id: String { demo }
        let symbol: String
        let title: String
        let detail: String
        /// The clip in Resources/TourDemos (made by scripts/render-tour-demos.swift); dark mode
        /// plays <demo>-dark.
        let demo: String
        var keys: [String] = []
    }

    fileprivate struct Chapter: Identifiable {
        var id: String { name }
        let name: String
        let features: [Feature]
    }

    private var chapters: [Chapter] {
        [
            Chapter(name: "Send from anywhere", features: [
                Feature(symbol: "folder", title: "Files in Finder",
                        detail: "Select photos, documents or folders and press the keys.",
                        demo: "1-finder", keys: finderKeys),
                Feature(symbol: "doc.on.clipboard", title: "Your clipboard",
                        detail: "Text, a link, an image or copied files.",
                        demo: "2-clipboard", keys: clipboardKeys.combo.symbols),
                Feature(symbol: "safari", title: "The page you're reading",
                        detail: "From Safari, Chrome, Edge, Brave or Arc.",
                        demo: "3-browser", keys: tabKeys.combo.symbols),
                Feature(symbol: "square.and.arrow.up", title: "Share menu & right-click",
                        detail: "“Send to My Phone” in Photos, Preview, Safari and on selected text.",
                        demo: "4-share"),
            ]),
            Chapter(name: "It takes care of the rest", features: [
                Feature(symbol: "hourglass", title: "A waiting list",
                        detail: "Phone asleep? Sends wait in the menu bar and go by themselves when it's back.",
                        demo: "6-waiting"),
                Feature(symbol: "arrow.clockwise", title: "Send Again",
                        detail: "Your last sends are one click away in the menu bar.",
                        demo: "7-send-again"),
                Feature(symbol: "photo.on.rectangle.angled", title: "Smaller photos & videos",
                        detail: "Big ones shrink so they arrive fast. Date and place are kept.",
                        demo: "8-smaller"),
                Feature(symbol: "archivebox", title: "Folders as one zip",
                        detail: "One tap to accept on the phone instead of hundreds.",
                        demo: "9-zip"),
                Feature(symbol: "iphone.and.arrow.forward", title: "More than one device",
                        detail: "Save a tablet too, and send to one or to all at once.",
                        demo: "10-devices"),
            ]),
            Chapter(name: "Phone to Mac", features: [
                Feature(symbol: "arrow.down.circle", title: "Files save themselves",
                        detail: "From your own phone they go straight to Downloads. No prompt.",
                        demo: "11-saves"),
                Feature(symbol: "text.bubble", title: "Text lands on your clipboard",
                        detail: "Send a note or link from the phone, then press ⌘V on the Mac.",
                        demo: "12-text"),
                Feature(symbol: "lock.shield", title: "Strangers have to ask",
                        detail: "Your phone is recognized by its encryption key. Anyone else needs your OK.",
                        demo: "13-strangers"),
                Feature(symbol: "tray.full", title: "Received list",
                        detail: "Recent arrivals are in the menu bar, one click from Finder.",
                        demo: "14-received"),
            ]),
        ]
    }

    private var features: [Feature] { chapters.flatMap(\.features) }
    private var lastStep: Int { features.count }
    private var current: Feature? { step == 0 ? nil : features[step - 1] }

    private var finderKeys: [String] {
        let keys = ShortcutStatus.current().keys
        return keys.isEmpty ? ["⌃", "⌘", "P"] : keys
    }

    // MARK: Layout

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step > 0 {
                TourProgress(chapters: chapters, step: step, go: go)
                    .padding(.top, 4)
                    .padding(.bottom, 20)
            }

            stage
                .frame(width: Self.stageSize.width, height: step == 0 ? 388 : Self.stageSize.height)
                .clipShape(RoundedRectangle(cornerRadius: step == 0 ? 22 : 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: step == 0 ? 22 : 18, style: .continuous)
                    .strokeBorder(Brand.edge, lineWidth: 1))
                .padding(.top, step == 0 ? 8 : 0)

            caption
                .id(step)
                .transition(captionTransition)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.top, step == 0 ? 28 : 20)

            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 20)
        // The title bar (28) sits above this, inside the window's 632.
        .frame(width: Self.size.width, height: Self.size.height - 28)
        .foregroundColor(Brand.ink)
        .background(WindowGlassBackground(dense: true))
        .background(
            // Arrow keys move through the tour like a slideshow.
            Group {
                Button("") { go(to: step + 1) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("") { go(to: step - 1) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("") { onFinish() }.keyboardShortcut(.cancelAction)
            }
            .opacity(0)
            .accessibilityHidden(true)
        )
    }

    /// The peach stage: the cover on step 0, the feature's clip after that.
    @ViewBuilder
    private var stage: some View {
        ZStack {
            LinearGradient(colors: Self.stageColors, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let feature = current {
                DemoClip(name: feature.demo + (colorScheme == .dark ? "-dark" : ""), autoplay: !reduceMotion)
                    .id(feature.demo)
                    .transition(.opacity)
                    .accessibilityLabel("Demo: \(feature.title)")
            } else {
                cover.transition(.opacity)
            }
        }
    }

    /// Peach in light mode, deep plum in dark.
    private static let stageColors = [Color(light: 0xF9D9C6, dark: 0x4A2638),
                                      Color(light: 0xF3C3B4, dark: 0x2A1520),
                                      Color(light: 0xE8B8C6, dark: 0x160A10)]

    private var cover: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 132, height: 132)
                .accessibilityHidden(true)
            Text("Your phone is one key away")
                .font(.brandDisplayFace(34))
                .tracking(-0.5)
                .foregroundColor(Brand.ink)
                .padding(.top, 18)
            Text("Send files, text and links from your Mac to your phone in a second,\nand bring them back the other way too.")
                .font(.system(size: 14))
                .foregroundColor(Brand.inkSoft)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
        }
        .padding(24)
    }

    @ViewBuilder
    private var caption: some View {
        if let feature = current {
            HStack(spacing: 14) {
                Image(systemName: feature.symbol)
                    .font(.system(size: 18))
                    .foregroundColor(Brand.accent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Brand.incoming.opacity(0.16)))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(feature.title)
                        .font(.brandDisplayFace(22))
                    Text(feature.detail)
                        .font(.system(size: 13))
                        .foregroundColor(Brand.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                if !feature.keys.isEmpty {
                    GlassKeyCaps(keys: feature.keys, size: 26)
                }
            }
            .frame(minHeight: 52)
            .accessibilityElement(children: .combine)
        } else {
            HStack(spacing: 16) {
                promise("wifi", "Stays on your Wi-Fi.\nNo cloud, no account.")
                promise("lock", "Encrypted, only to\ndevices you chose.")
                promise("gift", "Works with LocalSend,\nfree on iPhone and Android.")
            }
            .frame(height: 56)
        }
    }

    private func promise(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .foregroundColor(Brand.accent)
                .frame(width: 36, height: 36)
                .background(Circle().fill(Brand.incoming.opacity(0.16)))
                .accessibilityHidden(true)
            Text(text)
                .font(.brandBody)
                .foregroundColor(Brand.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if step == 0 {
                Button("Skip", action: onFinish)
                    .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: 36))
            } else {
                Button { go(to: step - 1) } label: {
                    Label("Back", systemImage: "chevron.left")
                }
                .labelStyle(CapsuleLabelStyle())
                .buttonStyle(CapsuleButtonStyle(kind: .secondary, height: 36))
                if step < lastStep {
                    Button("Skip Tour", action: onFinish)
                        .buttonStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(Brand.inkSoft)
                        .padding(.horizontal, 18)
                        .frame(height: 36)
                        .contentShape(Capsule())
                }
            }

            Spacer()

            if step > 0 {
                Text("\(step) of \(lastStep)")
                    .font(.system(size: 13, weight: .medium).monospacedDigit())
                    .foregroundColor(Brand.inkSoft)
            }

            Button(step == 0 ? "Show Me Around" : step < lastStep ? "Next" : "Done") {
                if step < lastStep { go(to: step + 1) } else { onFinish() }
            }
            .buttonStyle(CapsuleButtonStyle(kind: .primary, height: 40, returnHint: true))
            .keyboardShortcut(.defaultAction)
        }
        .frame(height: 40)
    }

    private func go(to index: Int) {
        guard index != step, (0...lastStep).contains(index) else { return }
        forward = index > step
        withAnimation(reduceMotion ? .none : .easeOut(duration: 0.3)) { step = index }
    }

    private var captionTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .offset(x: forward ? 24 : -24).combined(with: .opacity),
            removal: .opacity)
    }
}

// MARK: - Progress

/// One short segment per feature, grouped by chapter with its name underneath.
/// Filled segments are behind you; click any segment to jump to it.
private struct TourProgress: View {
    let chapters: [WelcomeTour.Chapter]
    let step: Int
    let go: (Int) -> Void

    private let groupGap: CGFloat = 16
    private let segmentGap: CGFloat = 4

    var body: some View {
        GeometryReader { proxy in
            // Every segment gets the same width, so a chapter's length shows how much is in it.
            let total = chapters.reduce(0) { $0 + $1.features.count }
            let gaps = groupGap * CGFloat(chapters.count - 1) + segmentGap * CGFloat(total - chapters.count)
            let segment = max(8, (proxy.size.width - gaps) / CGFloat(total))
            HStack(alignment: .top, spacing: groupGap) {
                ForEach(Array(chapters.enumerated()), id: \.element.id) { chapterIndex, chapter in
                    let first = 1 + chapters[..<chapterIndex].reduce(0) { $0 + $1.features.count }
                    let count = chapter.features.count
                    let isCurrent = (first..<(first + count)).contains(step)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: segmentGap) {
                            ForEach(Array(chapter.features.enumerated()), id: \.element.id) { offset, feature in
                                let index = first + offset
                                Capsule()
                                    .fill(index <= step ? Brand.brandLead : Brand.fillStrong)
                                    .frame(width: segment, height: 4)
                                    .padding(.vertical, 5)
                                    .contentShape(Rectangle())
                                    .padding(.vertical, -5)
                                    .onTapGesture { go(index) }
                                    .help(feature.title)
                                    .accessibilityElement()
                                    .accessibilityLabel(feature.title)
                                    .accessibilityAddTraits(index == step ? [.isButton, .isSelected] : .isButton)
                                    .accessibilityAction { go(index) }
                            }
                        }
                        Text(chapter.name)
                            .font(.system(size: 12, weight: isCurrent ? .semibold : .medium))
                            .foregroundColor(isCurrent ? Brand.ink : Brand.inkSoft)
                            .lineLimit(1)
                            .onTapGesture { go(first) }
                    }
                    .frame(width: segment * CGFloat(count) + segmentGap * CGFloat(count - 1), alignment: .leading)
                }
            }
        }
        .frame(height: 28)
    }
}

/// A muted clip player that replays its clip until a different one is chosen.
private struct DemoClip: NSViewRepresentable {
    let name: String?
    var autoplay = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.player = context.coordinator.player
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateNSView(_ view: PlayerView, context: Context) {
        context.coordinator.load(name, autoplay: autoplay)
    }

    static func dismantleNSView(_ view: PlayerView, coordinator: Coordinator) {
        coordinator.player.pause()
    }

    final class PlayerView: NSView {
        let playerLayer = AVPlayerLayer()
        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.addSublayer(playerLayer)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() {
            super.layout()
            playerLayer.frame = bounds
        }
    }

    final class Coordinator {
        let player = AVPlayer()
        private var current: String?
        private var observer: NSObjectProtocol?

        init() {
            player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
        }

        func load(_ name: String?, autoplay: Bool) {
            guard name != current else { return }
            current = name
            if let observer { NotificationCenter.default.removeObserver(observer) }
            guard let name, let url = Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: "TourDemos") else {
                player.replaceCurrentItem(with: nil)
                return
            }
            let item = AVPlayerItem(url: url)
            player.replaceCurrentItem(with: item)
            observer = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                self?.player.seek(to: .zero)
                self?.player.play()
            }
            if autoplay {
                player.play()
            } else {
                // Reduce Motion: show a still from the middle of the clip.
                player.seek(to: CMTime(seconds: 5.5, preferredTimescale: 600))
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}
