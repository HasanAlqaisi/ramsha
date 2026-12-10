import SwiftUI
import AppKit

/// Welcome intro, the "Mac-to-Phone beam": on the very first launch a Mac and a phone appear over
/// the desktop, a beam arcs between them, three files fly across and the phone turns green with a check.
/// Then the devices fold into the Ramsha mark (ر and its echo), the wash clears, and the mark
/// flies up and settles exactly on the menu bar icon.
/// It draws in a see-through, click-through window over the desktop and then closes itself.
@MainActor
enum WelcomeIntro {
    static let seenKey = "Ramsha.didSeeWelcomeIntro"
    static let duration: Double = 4.75
    static let stillDuration: Double = 2.0

    private static var window: NSWindow?
    private static var keyMonitor: Any?
    private static var finish: (() -> Void)?

    /// Plays the flight once per Mac. Calls `completion` right away if it was already seen.
    static func playIfFirstLaunch(completion: @escaping () -> Void) {
        guard !UserDefaults.standard.bool(forKey: seenKey) else { completion(); return }
        UserDefaults.standard.set(true, forKey: seenKey)
        play(completion: completion)
    }

    static func play(completion: @escaping () -> Void = {}) {
        // Play on the screen that shows our menu bar icon, if macOS has placed it already.
        guard window == nil, let screen = statusItemFrame()?.screen ?? NSScreen.main else { completion(); return }
        // Reduce Motion: the last frame for a moment, without the beam or the flying files.
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let length = still ? stillDuration : duration

        let frame = screen.frame
        let center = CGPoint(x: frame.width / 2, y: frame.height * 0.5)
        let target = IntroTarget(end: viewPoint(menuBarTarget(on: screen), in: frame))
        // Right after launch the menu bar icon often isn't placed yet, so look again
        // before the dot flies to it.
        for delay in [0.2, 0.6, 1.2, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                if let icon = statusItemFrame(), icon.screen == screen {
                    target.end = viewPoint(CGPoint(x: icon.frame.midX, y: icon.frame.midY), in: frame)
                }
            }
        }

        let view = BeamView(center: center, target: target, duration: length, still: still)
        let host = NSHostingView(rootView: view)
        let overlay = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        overlay.contentView = host
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.ignoresMouseEvents = true
        overlay.level = .statusBar
        overlay.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        overlay.isReleasedWhenClosed = false
        overlay.setFrame(frame, display: true)
        overlay.orderFrontRegardless()
        window = overlay
        finish = completion

        // Any key skips it.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { _ in
            end_()
            return nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + length) { end_() }
    }

    private static func end_() {
        guard let overlay = window else { return }
        window = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        overlay.orderOut(nil)
        overlay.close()
        let done = finish
        finish = nil
        done?()
    }

    /// Where Ramsha's menu bar icon is. Falls back to the right side of the menu bar.
    private static func menuBarTarget(on screen: NSScreen) -> CGPoint {
        if let icon = statusItemFrame(), icon.screen == screen {
            return CGPoint(x: icon.frame.midX, y: icon.frame.midY)
        }
        let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        return CGPoint(x: screen.frame.maxX - 240, y: screen.frame.maxY - max(menuBarHeight, 24) / 2)
    }

    /// The menu bar icon's window, once macOS has placed it on a screen.
    private static func statusItemFrame() -> (frame: CGRect, screen: NSScreen)? {
        for window in NSApp.windows where String(describing: type(of: window)).contains("StatusBar") {
            let f = window.frame
            guard f.width > 0, f.width < 200,
                  let screen = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: f.midX, y: f.midY)) })
            else { continue }
            return (f, screen)
        }
        return nil
    }

    /// Screen coordinates (origin bottom-left) to the overlay view's (origin top-left).
    private static func viewPoint(_ p: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: p.x - frame.minX, y: frame.maxY - p.y)
    }
}

/// Where the dot flies; updated once the menu bar icon has been found.
@MainActor
private final class IntroTarget: ObservableObject {
    @Published var end: CGPoint
    init(end: CGPoint) { self.end = end }
}

/// The animation itself, drawn frame by frame, as in the comp: line drawings on a soft wash
/// (ink on light, light lines in dark mode), a coral beam and files, and a green phone at the end.
/// Timeline (seconds): devices pop in 0–0.5, beam draws 0.6–1.0, files fly 1.1–2.3, phone turns green
/// with a check 2.3–2.55, devices fade together 2.7–3.1 while the mark writes itself 2.85–3.6,
/// the wash clears 3.6–3.95 (nothing moves to the menu bar before it's gone), the mark flies into
/// the menu bar icon 3.95–4.6 and hands over to the real icon 4.6–4.75.
private struct BeamView: View {
    let center: CGPoint
    @ObservedObject var target: IntroTarget
    let duration: Double
    /// Reduce Motion: hold the finished frame (devices and the check) and fade.
    var still = false
    private var end: CGPoint { target.end }
    @State private var began = Date()
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(began)
            Canvas { context, size in
                draw(in: &context, size: size, t: t)
            } symbols: {
                Image(systemName: "photo.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).tag("f0")
                Image(systemName: "doc.text.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).tag("f1")
                Image(systemName: "link").font(.system(size: 15, weight: .bold)).foregroundStyle(.white).tag("f2")
            }
        }
        .ignoresSafeArea()
        .onAppear { began = Date() }
    }

    private func draw(in c: inout GraphicsContext, size: CGSize, t realTime: Double) {
        let dark = colorScheme == .dark
        let line = dark ? Color(hex: 0xFFEFE6) : Color(hex: 0x2B1822)
        let wash = dark ? Color(hex: 0x22151B).opacity(0.82) : Color(hex: 0xFFF7F2).opacity(0.8)
        let coral = dark ? Color(hex: 0xFF8760) : Color(hex: 0xE9643F)
        let screen = dark ? Color(hex: 0x4A2638) : Color(hex: 0xFFE4D6)
        let sent = dark ? Color(hex: 0x5AD39B) : Color(hex: 0x1E8A5C)
        let fileColors = [coral, Color(hex: 0x7B2D5B), Color(hex: 0xF0A9CF)]
        let fadeOut = 1 - seg(realTime, duration - (still ? 0.4 : 0.5), duration)
        // The still version draws the moment the check has landed, faded in and out.
        let t = still ? 2.6 : realTime
        if still { c.opacity = seg(realTime, 0, 0.3) * fadeOut }

        // A soft wash in the window colour, so the line drawing reads on any wallpaper.
        let washOut = still ? fadeOut : 1 - seg(t, 3.6, 3.95)
        c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(wash.opacity(seg(t, 0, 0.35) * washOut)))

        let gap = min(size.width * 0.18, 260)
        let mac = CGPoint(x: center.x - gap, y: center.y)
        let phone = CGPoint(x: center.x + gap, y: center.y + 4)
        let leave = easeInOut(seg(t, 2.7, 3.1))          // devices fade and drift together
        let devAlpha = seg(t, 0, 0.25) * (1 - leave)
        let devScale = back(seg(t, 0, 0.5)) * (1 - 0.25 * leave)
        let macPos = CGPoint(x: mac.x + (center.x - mac.x) * leave * 0.4, y: mac.y)
        let phonePos = CGPoint(x: phone.x + (center.x - phone.x) * leave * 0.4, y: phone.y)
        let done = seg(t, 2.3, 2.55)

        func layer(at p: CGPoint, _ body: (inout GraphicsContext) -> Void) {
            guard devAlpha > 0 else { return }
            var d = c
            d.opacity = devAlpha
            d.translateBy(x: p.x, y: p.y)
            d.scaleBy(x: devScale, y: devScale)
            body(&d)
        }
        let stroke = StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round)
        // The Mac: an outlined screen on a stand.
        layer(at: macPos) { d in
            let screenRect = CGRect(x: -100, y: -78, width: 200, height: 132)
            d.stroke(Path(roundedRect: screenRect, cornerRadius: 12, style: .continuous), with: .color(line), style: stroke)
            var stand = Path()
            stand.move(to: CGPoint(x: -14, y: 54)); stand.addLine(to: CGPoint(x: -20, y: 78))
            stand.move(to: CGPoint(x: 14, y: 54)); stand.addLine(to: CGPoint(x: 20, y: 78))
            stand.move(to: CGPoint(x: -44, y: 78)); stand.addLine(to: CGPoint(x: 44, y: 78))
            d.stroke(stand, with: .color(line), style: stroke)
        }
        // The phone: a peach screen in an ink outline that turns green when everything has arrived.
        layer(at: phonePos) { d in
            let body = Path(roundedRect: CGRect(x: -38, y: -72, width: 76, height: 144), cornerRadius: 16, style: .continuous)
            d.fill(body, with: .color(screen))
            if done > 0 { d.fill(body, with: .color(sent.opacity(done))) }
            d.stroke(body, with: .color(line), style: stroke)
            d.fill(Path(roundedRect: CGRect(x: -10, y: -62, width: 20, height: 5), cornerRadius: 2.5), with: .color(line))
            if done > 0 {
                let r = 20 * back(done)
                var check = Path()
                check.move(to: CGPoint(x: -r * 0.55, y: r * 0.02))
                check.addLine(to: CGPoint(x: -r * 0.15, y: r * 0.42))
                check.addLine(to: CGPoint(x: r * 0.6, y: -r * 0.4))
                d.stroke(check, with: .color(.white), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
        }

        // The coral beam arcs from the Mac's screen to the phone.
        let from = CGPoint(x: macPos.x + 40, y: macPos.y - 84)
        let to = CGPoint(x: phonePos.x, y: phonePos.y - 80)
        let ctrl = CGPoint(x: (from.x + to.x) / 2, y: center.y - 230)
        let drawn = seg(t, 0.6, 1.0)
        if drawn > 0 && devAlpha > 0 && !still {
            var arc = Path()
            arc.move(to: from)
            arc.addQuadCurve(to: to, control: ctrl)
            var b = c
            b.opacity = devAlpha
            b.stroke(arc.trimmedPath(from: 0, to: drawn), with: .color(coral),
                     style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: [0.1, 11]))
        }

        // Three files fly across.
        for i in 0..<3 where !still {
            let u = seg(t, 1.1 + Double(i) * 0.22, 1.85 + Double(i) * 0.22)
            guard u > 0 && u < 1 else { continue }
            let p = bezier(from, ctrl, to, easeInOut(u))
            let pop = u < 0.15 ? back(u / 0.15) : (u > 0.85 ? 1 - (u - 0.85) / 0.15 * 0.6 : 1)
            let rect = CGRect(x: p.x - 17 * pop, y: p.y - 17 * pop, width: 34 * pop, height: 34 * pop)
            var f = c
            f.addFilter(.shadow(color: Color.black.opacity(dark ? 0.35 : 0.15), radius: 6, y: 3))
            f.fill(Path(roundedRect: rect, cornerRadius: 9 * pop), with: .color(fileColors[i]))
            if let sym = c.resolveSymbol(id: "f\(i)") {
                var g = c
                g.translateBy(x: p.x, y: p.y)
                g.scaleBy(x: pop, y: pop)
                g.draw(sym, at: .zero)
            }
        }

        guard !still else { return }

        // The Ramsha mark writes itself where the devices met: ر first, then its echo.
        let markSize: CGFloat = 170
        let markCenter = CGPoint(x: center.x, y: center.y - 10)
        let iconSize: CGFloat = 18
        let flight = seg(t, 3.95, 4.6)
        let markColors = dark
            ? [Color(hex: 0xFFE9DA), Color(hex: 0xFFA97F)]
            : [Color(hex: 0x6B3052), Color(hex: 0x1F0E17)]
        let echoColors = [Color(hex: 0xFFB896), Color(hex: 0xEE5434)]

        func placement(_ u: Double) -> (CGPoint, CGFloat) {
            let k = easeInOut(u)
            // Up and over to the icon, not a straight line.
            let ctrl = CGPoint(x: markCenter.x + (end.x - markCenter.x) * 0.25, y: end.y + 40)
            let p = bezier(markCenter, ctrl, end, k)
            return (p, markSize + (iconSize - markSize) * k)
        }
        func drawMark(_ path: Path, written: Double, at u: Double, colors: [Color], fade: Double) {
            guard written > 0, fade > 0 else { return }
            let (p, size) = placement(u)
            let scale = size / 1024
            var m = c
            m.opacity = fade
            m.translateBy(x: p.x, y: p.y)
            m.scaleBy(x: scale, y: scale)
            m.translateBy(x: -512, y: -512)
            if u > 0 && u < 1 {
                m.addFilter(.shadow(color: colors[1].opacity(0.45), radius: 10 / scale))
            }
            m.stroke(path.trimmedPath(from: 0, to: easeOut(written)),
                     with: .linearGradient(Gradient(colors: colors), startPoint: CGPoint(x: 512, y: 200),
                                           endPoint: CGPoint(x: 512, y: 840)),
                     style: StrokeStyle(lineWidth: 128, lineCap: .round))
        }
        // Once it sits on the icon, it hands over to the real one.
        let fade = 1 - seg(t, 4.6, 4.75)
        drawMark(Self.raPath, written: seg(t, 2.85, 3.35), at: flight, colors: markColors, fade: fade)
        drawMark(Self.echoPath, written: seg(t, 3.15, 3.6), at: flight, colors: echoColors, fade: fade)
    }

    /// The mark's two strokes, centre lines on the icon's 1024 grid (Resources/Ramsha.icon), drawn 128 wide.
    private static let raPath: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 712, y: 250))
        p.addCurve(to: CGPoint(x: 332, y: 780), control1: CGPoint(x: 712, y: 640), control2: CGPoint(x: 600, y: 780))
        return p
    }()
    private static let echoPath: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 510, y: 235))
        p.addCurve(to: CGPoint(x: 312, y: 510), control1: CGPoint(x: 510, y: 450), control2: CGPoint(x: 450, y: 510))
        return p
    }()

    private func bezier(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ u: Double) -> CGPoint {
        let v = 1 - u
        return CGPoint(x: v * v * a.x + 2 * v * u * c.x + u * u * b.x, y: v * v * a.y + 2 * v * u * c.y + u * u * b.y)
    }
    private func circle(_ p: CGPoint, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
    }
    private func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
    private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
    private func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
    private func easeInOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    /// A little overshoot, like a spring.
    private func back(_ x: Double) -> Double {
        let k = 2.2, y = x - 1
        return 1 + (k + 1) * y * y * y + k * y * y
    }
}
