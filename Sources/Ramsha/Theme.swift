import SwiftUI
import AppKit

// MARK: - Colours

/// Ramsha's palette, "the Echo" (see DESIGN.md). Every colour comes from `Color.Ramsha` (DesignTokens.swift).
/// Peach glass is the room, plum ink is what stays, coral is only for actions and the moment of sending.
/// Plum is for structure and anything arriving. Green = sent, blue-violet = waiting, red = failed, status only.
enum Brand {
    typealias T = Color.Ramsha

    // Coral: main buttons, send progress, the echo while sending. Never decoration or errors.
    static let brandLead = T.coral
    /// Text and icons on coral.
    static let onBrand = T.onCoral
    /// Coral as small text ("Get it free").
    static let coralText = T.coralText

    /// Plum: links, small icons, toggles, badges, the "My Phone" tag.
    static let accent = T.plumText
    /// Anything arriving from the phone.
    static let incoming = T.plum
    /// Text on a plum fill: white in light mode, ink on the light plum of dark mode.
    static let onPlum = Color(light: 0xFFFFFF, dark: 0x2B1822)

    static let success = T.sent
    /// Your phone isn't there yet: a pause, not a problem.
    static let waiting = T.waiting
    static let waitingText = T.waiting
    static let onWaiting = Color(light: 0xFFFFFF, dark: 0x1C1116)
    static let failed = T.failed
    static let onlineDot = Color(hex: 0x5AD39B)

    static let ink = T.text
    static let inkSoft = T.textSecondary
    static let inkTertiary = T.textTertiary
    static let edge = T.edge
    static let fill = T.fill
    static let fillStrong = T.fillStrong
    static let separator = T.separator
    /// The ink card: the phone at the top of the menu bar panel.
    static let cardFill = T.inkCard
    static let onCard = T.onInk
    static let onCardSoft = T.onInkSecondary
    static let inkFill = T.inkFill

    /// SF Pro (the system's Inter-like face) for names and headings.
    static func title(_ size: CGFloat = 17, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }
    static func body(_ size: CGFloat = 13, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Corner radii. Pick by what the shape is, not by eye.
    enum Radius {
        /// Thumbnails, key caps, tiny chips.
        static let small: CGFloat = 6
        /// Menu rows (hover and selection shapes).
        static let row: CGFloat = RamshaMetrics.rowRadius
        /// The ink card, grouped rows, the file row.
        static let group: CGFloat = RamshaMetrics.cardRadius
        /// The menu bar panel, the drop area.
        static let card: CGFloat = RamshaMetrics.panelRadius
        /// Pop-ups.
        static let popUp: CGFloat = RamshaMetrics.popUpRadius
        /// Windows.
        static let hero: CGFloat = RamshaMetrics.windowRadius
    }
}

/// The type scale. SF Pro throughout, semibold for names and titles, regular for reading.
/// Nothing smaller than 11 pt.
extension Font {
    /// The phone's name on the big card, tour headlines. 24 bold.
    static var brandDisplay: Font { Brand.title(24, weight: .bold) }
    /// Window and step titles. 20 semibold.
    static var brandTitle: Font { Brand.title(20) }
    /// Compact titles: the phone name in the menu bar, sheet titles. 17 semibold.
    static var brandTitle3: Font { Brand.title(17) }
    /// Card and pop-up titles, file names. 15 semibold.
    static var brandHeadline: Font { Brand.body(15, weight: .semibold) }
    /// Row titles, labels, controls. 13 medium.
    static var brandBody: Font { Brand.body(13, weight: .medium) }
    /// Emphasised row titles and main buttons. 13 semibold.
    static var brandBodyStrong: Font { Brand.body(13, weight: .semibold) }
    /// Descriptions, help text, status lines. 12 regular.
    static var brandDetail: Font { Brand.body(12) }
    /// Emphasised detail: links, small buttons, status on the ink card. 12 semibold.
    static var brandDetailStrong: Font { Brand.body(12, weight: .semibold) }
    /// Timestamps and metadata. 11 regular.
    static var brandCaption: Font { Brand.body(11) }
    /// Section labels and tags. 11 semibold.
    static var brandEyebrow: Font { Brand.body(11, weight: .semibold) }
    /// Readex Pro, for brand moments only (the tour's titles). Bundled in Resources/Fonts.
    static func brandDisplayFace(_ size: CGFloat) -> Font {
        .custom("Readex Pro", size: size).weight(.semibold)
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// A colour that follows the Mac's light or dark appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

// MARK: - Glass

extension View {
    /// A Liquid Glass surface. Real glass on macOS 26 and later; frosted material before that.
    @ViewBuilder
    func glassSurface(cornerRadius: CGFloat = Brand.Radius.card, tint: Color? = nil, interactive: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(macOS 26.0, *) {
            self.glassEffect(interactive ? .regular.tint(tint).interactive() : .regular.tint(tint), in: shape)
        } else {
            self
                .background(shape.fill(.ultraThinMaterial))
                .background(shape.fill(tint ?? .clear))
                .overlay(shape.strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
        }
    }

    /// The ink card: your phone at the top of the menu bar panel. Plum ink, onInk text.
    func brandCard(cornerRadius: CGFloat = Brand.Radius.group) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(shape.fill(Brand.cardFill))
            .shadow(color: Color(hex: 0x2B1822).opacity(0.18), radius: 6, y: 2)
    }

    /// Sheets (pairing, shortcuts): the window's peach surface instead of the plain system sheet.
    func sheetSurface() -> some View {
        background(Color.Ramsha.glassTint.ignoresSafeArea())
    }

    /// Grouped rows (settings groups, the file row, the waiting list): a faint fill with a hairline edge.
    func groupSurface(cornerRadius: CGFloat = Brand.Radius.group, tint: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return self
            .background(shape.fill(tint.map { $0.opacity(0.12) } ?? Brand.fill))
            .overlay(shape.strokeBorder(tint.map { $0.opacity(0.28) } ?? Brand.edge, lineWidth: 1).allowsHitTesting(false))
    }
}

/// Window background. On macOS 26+ it is real Liquid Glass, so the desktop shows through;
/// a tint keeps text readable. Older macOS gets a frosted material.
struct WindowGlassBackground: View {
    var cornerRadius: CGFloat = 0
    /// False when the window already has (clear) system glass behind us.
    var drawsGlass = true
    /// Text-heavy windows (Settings) need the desktop behind them almost gone.
    var dense = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if !drawsGlass {
                Color.clear
            } else if #available(macOS 26.0, *) {
                WindowGlassView(cornerRadius: cornerRadius)
            } else {
                VisualEffectBackground(material: .hudWindow)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            }
            Group {
                // Our own tint layer (`glassTint`), so the window looks the same whether or not it's focused.
                // Text-heavy windows lay it on twice, so the desktop behind barely shows.
                Color.Ramsha.glassTint
                if dense { Color.Ramsha.glassTint.opacity(0.7) }
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .allowsHitTesting(false)
        }
        .ignoresSafeArea()
    }
}

@available(macOS 26.0, *)
private struct WindowGlassView: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.identifier = NSUserInterfaceItemIdentifier("RamshaGlass")
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {
        view.style = .clear
        view.cornerRadius = cornerRadius
        view.tintColor = nil
    }
}

/// Makes the menu bar panel's window show our clear glass instead of the system's frosted background.
/// macOS creates that window for us, so this finds the system background and changes it:
/// system Liquid Glass around the panel is switched to the clear style (and we skip our own
/// glass on top); system frosted views beside the content are hidden.
struct ClearWindowBackground: NSViewRepresentable {
    /// Called with true when the system already provides glass behind the panel.
    var onSystemGlass: (Bool) -> Void = { _ in }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { apply(from: view) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { apply(from: view) }
    }

    private func apply(from marker: NSView) {
        guard let window = marker.window, let content = window.contentView else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        logOnce(window: window, content: content)

        var systemGlass = false
        // 1. Glass or frosted views that wrap our content (ancestors).
        var ancestor = marker.superview
        while let view = ancestor {
            if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
                glass.style = .clear
                glass.tintColor = nil
                systemGlass = true
            }
            ancestor = view.superview
        }
        // 2. Frosted views drawn beside our content.
        var root: NSView = content
        while let sup = root.superview { root = sup }
        hideSiblings(in: root, keeping: content)
        window.invalidateShadow()
        onSystemGlass(systemGlass)
    }

    /// Hides system effect views outside our content. Never looks inside the content itself.
    private func hideSiblings(in view: NSView, keeping content: NSView) {
        for sub in view.subviews {
            if sub === content { continue }
            if content.isDescendant(of: sub) { hideSiblings(in: sub, keeping: content); continue }
            if sub.identifier?.rawValue == "RamshaGlass" { continue }
            if sub is NSVisualEffectView { sub.isHidden = true; continue }
            if #available(macOS 26.0, *), sub is NSGlassEffectView { sub.isHidden = true; continue }
            hideSiblings(in: sub, keeping: content)
        }
    }

    /// Writes the panel's view tree once, to ~/Library/Logs/Ramsha-panel.txt, for troubleshooting.
    private func logOnce(window: NSWindow, content: NSView) {
        guard !Self.logged else { return }
        Self.logged = true
        var root: NSView = content
        while let sup = root.superview { root = sup }
        var out = "window \(type(of: window))\n"
        func walk(_ v: NSView, _ d: Int) {
            var extra = ""
            if let e = v as? NSVisualEffectView { extra = " material=\(e.material.rawValue)" }
            if #available(macOS 26.0, *), let g = v as? NSGlassEffectView { extra = " glass style=\(g.style.rawValue)" }
            out += String(repeating: "  ", count: d) + "\(type(of: v))\(extra)\(v === content ? " <CONTENT>" : "")\n"
            if d < 8 { v.subviews.forEach { walk($0, d + 1) } }
        }
        walk(root, 0)
        try? out.write(toFile: NSHomeDirectory() + "/Library/Logs/Ramsha-panel.txt", atomically: true, encoding: .utf8)
    }
    private static var logged = false
}

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.identifier = NSUserInterfaceItemIdentifier("RamshaGlass")
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
    }
}

// MARK: - Buttons

/// Every button is a capsule. The kinds, from the design's component sheet.
enum CapsuleKind {
    /// Coral: the main action, and the moment of sending. Ink-brown text.
    case primary
    /// Plum: accepting something that arrives (Accept, Show in Finder, Copy).
    case incoming
    /// Neutral: Cancel, Change…, Close.
    case secondary
    /// On the ink card: Set Up My Phone….
    case onInk
    /// Coral text, no fill: "Get it free", "Type its IP address".
    case link
}

struct CapsuleButtonStyle: ButtonStyle {
    var kind: CapsuleKind = .secondary
    var height: CGFloat = RamshaMetrics.buttonRegular
    /// Stretch to the available width (the label stays its own size).
    var fullWidth = false
    /// Show "↩" after the label: this button is the default action (Return).
    var returnHint = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let big = height >= 32
        let pressed = configuration.isPressed && isEnabled
        return HStack(spacing: 4) {
            configuration.label
            if returnHint {
                Text("↩").fontWeight(.medium).opacity(0.78).accessibilityHidden(true)
            }
        }
        .font(.system(size: big ? 15 : 13, weight: .semibold))
        .lineLimit(1)
        .fixedSize()
        .foregroundColor(isEnabled ? foreground : Brand.inkTertiary)
        .padding(.horizontal, big ? 18 : 14)
        .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
        .background(Capsule().fill(isEnabled ? background : Brand.fill))
        .overlay(Capsule().strokeBorder(isEnabled ? border : Brand.edge, lineWidth: 1))
        .overlay(Capsule().fill(Color.black.opacity(pressed ? 0.1 : 0)))
        .overlay(kind == .primary && isEnabled
                 ? Capsule().strokeBorder(Color.white.opacity(0.35), lineWidth: 1).mask(LinearGradient(colors: [.white, .clear], startPoint: .top, endPoint: .center))
                 : nil)
        .shadow(color: kind == .primary && isEnabled ? Brand.brandLead.opacity(0.35) : .clear, radius: 3, y: 2)
        .scaleEffect(pressed && !reduceMotion ? 0.97 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
        .contentShape(Capsule())
    }

    private var foreground: Color {
        switch kind {
        case .primary: return Brand.onBrand
        case .incoming: return Brand.onPlum
        case .secondary: return Brand.ink
        case .onInk: return Brand.onCard
        case .link: return Brand.coralText
        }
    }
    private var background: Color {
        switch kind {
        case .primary: return Brand.brandLead
        case .incoming: return Brand.incoming
        case .secondary: return Brand.fillStrong
        case .onInk: return Brand.inkFill
        case .link: return .clear
        }
    }
    private var border: Color {
        switch kind {
        case .primary: return Color(hex: 0x2B1208).opacity(0.14)
        case .incoming, .link: return .clear
        case .secondary: return Brand.edge
        case .onInk: return Brand.onCard.opacity(0.22)
        }
    }
}

/// A button on the ink card.
struct OnCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        CapsuleButtonStyle(kind: .onInk, height: RamshaMetrics.buttonSmall).makeBody(configuration: configuration)
    }
}

// MARK: - Pieces

/// Status as shape and colour, so colour is never the only signal:
/// ready/sent = filled dot, away/waiting = ring, failed = diamond, looking = dashed ring.
enum StatusKind { case ready, away, failed, looking }

struct StatusShape: View {
    let kind: StatusKind
    /// On the ink card, the colours lighten to read on plum.
    var onCard = false
    var size: CGFloat = RamshaMetrics.statusDot

    var body: some View {
        Group {
            switch kind {
            case .ready:
                Circle().fill(onCard ? Brand.onlineDot : Brand.success)
            case .away:
                Circle().strokeBorder(onCard ? Color(hex: 0xA3ADF2) : Brand.waiting, lineWidth: 1.5)
            case .failed:
                Rectangle().fill(Brand.failed).rotationEffect(.degrees(45)).scaleEffect(0.75)
            case .looking:
                Circle().strokeBorder(onCard ? Brand.onCardSoft : Brand.inkSoft,
                                      style: StrokeStyle(lineWidth: 1.5, dash: [2, 1.6]))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A small capsule tag: "My Phone" (plum), "File moved" (neutral), "Saved" (green).
struct TagBadge: View {
    let text: String
    var color: Color? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(color ?? Brand.inkSoft)
            .padding(.horizontal, 8)
            .frame(height: 20)
            .background(Capsule().fill((color ?? Brand.inkSoft).opacity(0.14)))
    }
}

/// A round icon badge for the big states in the main window: a soft tinted circle with the symbol in colour.
struct StatusBadge: View {
    let symbol: String
    var fill: AnyShapeStyle = AnyShapeStyle(Brand.fillStrong)
    var glow: Color = Brand.inkSoft
    var size: CGFloat = 64
    var glyph: Color? = nil

    var body: some View {
        ZStack {
            Circle().fill(glow.opacity(0.14)).frame(width: size, height: size)
            Circle().strokeBorder(glow.opacity(0.3), lineWidth: 1).frame(width: size, height: size)
            Image(systemName: symbol)
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundColor(glyph ?? glow)
        }
        .accessibilityHidden(true)
    }
}

/// Small round icon for list rows: a neutral circle with the symbol in secondary ink.
struct RowIcon: View {
    let symbol: String
    var color: Color = Brand.inkSoft
    var size: CGFloat = 24

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundColor(color)
            .frame(width: size, height: size)
            .background(Circle().fill(Brand.fillStrong))
            .accessibilityHidden(true)
    }
}

/// Progress: 6 pt, coral while sending, plum while receiving.
struct GlowProgressBar: View {
    let value: Double
    var fill: AnyShapeStyle = AnyShapeStyle(Brand.brandLead)
    var glow: Color = .clear
    var track: Color = Brand.fillStrong
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(fill)
                    .frame(width: max(6, geo.size.width * min(max(value, 0), 1)))
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: value)
            }
        }
        .frame(height: RamshaMetrics.progressHeight)
    }
}

/// Confetti for the "it arrived" moment. Fires once when it appears; with Reduce Motion, one frozen burst.
struct ConfettiBurst: View {
    var count = 26
    @State private var fired = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let colors: [Color] = [Color(hex: 0xE9643F), Color(hex: 0xFF8760), Color(hex: 0xFFC3A3), Color(hex: 0x7B2D5B), Color(hex: 0xF0A9CF), Color(hex: 0x5AD39B)]

    private struct Piece {
        let angle: Double, distance: CGFloat, spin: Double, size: CGSize, color: Color, delay: Double
    }

    private let pieces: [Piece] = (0..<26).map { i in
        Piece(angle: Double(i) / 26 * 2 * .pi + Double.random(in: -0.2...0.2),
              distance: CGFloat.random(in: 70...130),
              spin: Double.random(in: -260...260),
              size: CGSize(width: CGFloat.random(in: 5...8), height: CGFloat.random(in: 9...13)),
              color: ConfettiBurst.colors[i % ConfettiBurst.colors.count],
              delay: Double.random(in: 0...0.08))
    }

    var body: some View {
        ZStack {
            if reduceMotion {
                // The still version: a few pieces frozen around the badge.
                ForEach(0..<pieces.count, id: \.self) { i in
                    let p = pieces[i]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(p.color)
                        .frame(width: p.size.width * 0.8, height: p.size.height * 0.8)
                        .rotationEffect(.degrees(p.spin / 3))
                        .offset(x: cos(p.angle) * 50, y: sin(p.angle) * 50)
                        .opacity(i % 2 == 0 ? 1 : 0)
                }
            } else {
                ForEach(0..<pieces.count, id: \.self) { i in
                    let p = pieces[i]
                    RoundedRectangle(cornerRadius: 2)
                        .fill(p.color)
                        .frame(width: p.size.width, height: p.size.height)
                        .rotationEffect(.degrees(fired ? p.spin : 0))
                        .offset(x: fired ? cos(p.angle) * p.distance : 0,
                                y: fired ? sin(p.angle) * p.distance + 40 : 0)
                        .opacity(fired ? 0 : 1)
                        .animation(.easeOut(duration: 1.3).delay(p.delay), value: fired)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { fired = true } }
    }
}

/// Keyboard keys drawn as small caps: a faint fill, a hairline edge and a slightly heavier bottom edge.
struct GlassKeyCaps: View {
    let keys: [String]
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
                Text(key)
                    .font(.system(size: size > 20 ? 13 : 11, weight: .semibold))
                    .foregroundColor(Brand.ink)
                    .padding(.horizontal, key.count > 1 ? 6 : 0)
                    .frame(minWidth: size, minHeight: size)
                    .background(shape.fill(Brand.fillStrong))
                    .overlay(shape.strokeBorder(Brand.edge, lineWidth: 1))
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Brand.edge).frame(height: 1).padding(.horizontal, 3)
                    }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(keys.joined(separator: " "))
    }
}

// MARK: - Floating panel helpers

/// Auto-dismiss timer that pauses while the pointer hovers over a floating panel.
@MainActor
final class HoverPausableTimer {
    private var task: Task<Void, Never>?
    private var remaining: TimeInterval?
    private var startedAt: Date?
    private var onExpire: (() -> Void)?
    private(set) var isHovered = false

    func schedule(after seconds: TimeInterval, action: @escaping () -> Void) {
        cancel()
        remaining = seconds
        onExpire = action
        if !isHovered {
            startCountdown(seconds)
        }
    }

    func setHovered(_ hovered: Bool) {
        guard isHovered != hovered else { return }
        isHovered = hovered
        if hovered {
            if let startedAt, let rem = remaining {
                let elapsed = Date().timeIntervalSince(startedAt)
                remaining = max(0.8, rem - elapsed)
            }
            task?.cancel()
            task = nil
            startedAt = nil
        } else if let rem = remaining, onExpire != nil {
            startCountdown(rem)
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        remaining = nil
        startedAt = nil
        onExpire = nil
    }

    /// Cancels any pending countdown and clears hover state (used when hiding a panel).
    func reset() {
        cancel()
        isHovered = false
    }

    private func startCountdown(_ seconds: TimeInterval) {
        task?.cancel()
        startedAt = Date()
        let action = onExpire
        task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            guard !Task.isCancelled, let self, !self.isHovered else { return }
            self.remaining = nil
            self.startedAt = nil
            self.onExpire = nil
            self.task = nil
            action?()
        }
    }
}

/// Tracks pointer hover even inside a non-activating panel while another app is frontmost.
struct PanelHoverTracker: NSViewRepresentable {
    var onHoverChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingNSView {
        let view = TrackingNSView()
        view.onHoverChange = onHoverChange
        return view
    }

    func updateNSView(_ view: TrackingNSView, context: Context) {
        view.onHoverChange = onHoverChange
    }

    final class TrackingNSView: NSView {
        var onHoverChange: ((Bool) -> Void)?
        private var trackingArea: NSTrackingArea?
        private var isInside = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let trackingArea { removeTrackingArea(trackingArea) }
            let area = NSTrackingArea(
                rect: .zero,
                options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: self,
                userInfo: nil
            )
            addTrackingArea(area)
            trackingArea = area
            syncInitialHover()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            syncInitialHover()
        }

        private func syncInitialHover() {
            guard let window, window.isVisible else {
                updateHover(false)
                return
            }
            let loc = convert(window.mouseLocationOutsideOfEventStream, from: nil)
            updateHover(bounds.contains(loc))
        }

        override func mouseEntered(with event: NSEvent) {
            updateHover(true)
        }

        override func mouseExited(with event: NSEvent) {
            updateHover(false)
        }

        private func updateHover(_ inside: Bool) {
            guard isInside != inside else { return }
            isInside = inside
            onHoverChange?(inside)
        }
    }
}
