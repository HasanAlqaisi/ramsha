import SwiftUI
import AppKit

// Feature demo clips for the tour. 640×360 logical, rendered at 2× (1280×720), 6.1 s each: the scene at 1.5× slower,
// then 1 s on the finished result. No fade in or out, so the first and last frames are fully visible.
// Writes PNG frames to frames/<name>/. Encode each as HEVC (half the size of H.264, hardware-decoded on macOS 13+):
//   ffmpeg -framerate 30 -i frames/<name>/%03d.png -c:v libx265 -preset slow -crf 28 -tag:v hvc1 \
//          -pix_fmt yuv420p -an -movflags +faststart Resources/TourDemos/<name>.mp4
// Website clips: TRANSPARENT=1 writes frames-alpha/<name>/ with no background. Encode each twice, since
// Chrome, Firefox and Edge play VP9 with alpha and Safari plays HEVC with alpha:
//   ffmpeg -framerate 30 -i frames-alpha/<name>/%03d.png -c:v libvpx-vp9 -pix_fmt yuva420p -b:v 0 -crf 36 \
//          -row-mt 1 -an docs/media/<name>.webm
//   ffmpeg -framerate 30 -i frames-alpha/<name>/%03d.png -c:v hevc_videotoolbox -allow_sw 1 -alpha_quality 0.6 \
//          -q:v 50 -tag:v hvc1 -pix_fmt bgra -an -movflags +faststart docs/media/<name>.mov
// THEME=dark renders the dark-mode set instead (frames-dark/, frames-alpha-dark/); encode those as <name>-dark.*.
// The app picks the clip that matches its appearance.
// Build with: swiftc -parse-as-library -O "$PWD/scripts/render-tour-demos.swift" -o render
// (the absolute path lets it find the menu bar glyph in Resources/ from any folder).
let W: CGFloat = 640, H: CGFloat = 360, FPS = 30.0, DUR = 4.2
/// TRANSPARENT=1 leaves out the background so the website can float the clips on its own colours.
/// Frames go to frames-alpha/<name>/ instead.
let TRANSPARENT = ProcessInfo.processInfo.environment["TRANSPARENT"] == "1"
/// THEME=dark draws the dark-mode clips: light lines on the plum stage. The default is the light set:
/// ink lines and white surfaces on the peach stage, as in the tour's light mode.
let DARK = ProcessInfo.processInfo.environment["THEME"] == "dark"
func hex(_ v: Int, _ a: Double = 1) -> Color {
    Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255).opacity(a)
}
let ink = hex(0x2B1822)
/// Text and lines that sit on the stage or on a surface.
let fg = DARK ? hex(0xFFEFE6) : ink
/// Menus, panels and prompts.
let sheet = DARK ? hex(0x2A1A22) : hex(0xFFFCFA)
/// The ink card at the top of Ramsha's menu bar panel.
let inkCard = DARK ? hex(0x3A2430) : ink
let coralText = DARK ? hex(0xFF8760) : hex(0xB8361F)
let sentText = DARK ? hex(0x5AD39B) : hex(0x1E8A5C)
/// Drop shadows: black over the dark stage, a soft ink over the peach one.
func shade(_ a: Double) -> Color { DARK ? .black.opacity(a) : ink.opacity(a * 0.4) }
/// Glassy surfaces. Light: near-white. Dark: white glass over the plum stage; without that stage
/// (TRANSPARENT) a floating surface gets the solid colour it had over it.
func glass(_ a: Double) -> Color {
    guard DARK else { return .white.opacity(min(0.97, 0.6 + a * 2.5)) }
    guard TRANSPARENT else { return .white.opacity(a) }
    let base = (0.11, 0.067, 0.086)
    return Color(red: base.0 + (1 - base.0) * a, green: base.1 + (1 - base.1) * a, blue: base.2 + (1 - base.2) * a)
}
/// Video time → scene time: play 1.5× slower, then hold the finished result for 1 s and end there.
/// No fade in or out: the first and last frames are fully visible.
let SLOW = 1.5, HOLD_AT = 3.4, HOLD = 1.0
let VIDEO_LEN = HOLD_AT * SLOW + HOLD
func sceneTime(_ r: Double) -> Double { min(r / SLOW, HOLD_AT) }
// The Echo palette (see DESIGN.md): coral for sending, plum-pink for incoming, green for sent.
let brandA = Color(red: 0xD4 / 255, green: 0x44 / 255, blue: 0x2A / 255)
let brandB = Color(red: 0xFF / 255, green: 0x87 / 255, blue: 0x60 / 255)
let pink = Color(red: 0xF0 / 255, green: 0xA9 / 255, blue: 0xCF / 255)
let orange = Color(red: 1, green: 0.66, blue: 0.40)
let green = Color(red: 0x4F / 255, green: 0xC4 / 255, blue: 0x8E / 255)
/// Plum-pink for things coming in from the phone.
let violet = DARK ? pink : hex(0x7B2D5B)
/// "Waiting for your phone".
let amber = DARK ? hex(0x8A93E8) : hex(0x5868C4)
let phoneC = CGPoint(x: 548, y: 182)
/// Phone and tablet: an ink body, and a peach screen (light) or a plum one (dark).
let bezel = DARK ? Color(red: 0.12, green: 0.08, blue: 0.10) : ink
let screenColors = DARK ? [Color(red: 0.36, green: 0.15, blue: 0.27), Color(red: 0.19, green: 0.10, blue: 0.15)] : [hex(0xFFF1E8), hex(0xFBD6C4)]

func clamp(_ x: Double) -> Double { min(max(x, 0), 1) }
func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
func easeInOut(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
func back(_ x: Double) -> Double { let c = 2.0; let y = x - 1; return 1 + (c + 1) * y * y * y + c * y * y }
func lerp(_ a: CGPoint, _ b: CGPoint, _ u: Double) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u) }
func bez(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ u: Double) -> CGPoint { lerp(lerp(a, c, u), lerp(c, b, u), u) }
func circle(_ p: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
func rr(_ r: CGRect, _ c: CGFloat) -> Path { Path(roundedRect: r, cornerRadius: c, style: .continuous) }

struct D {
    var c: GraphicsContext
    let t: Double

    mutating func text(_ s: String, _ p: CGPoint, size: CGFloat = 12, weight: Font.Weight = .semibold, color: Color = fg, anchor: UnitPoint = .center, rounded: Bool = false) {
        c.draw(Text(s).font(.system(size: size, weight: weight, design: rounded ? .rounded : .default)).foregroundColor(color), at: p, anchor: anchor)
    }

    /// Text that floats on the background. In transparent mode it sits on a dark pill so it reads on any page.
    mutating func caption(_ s: String, _ p: CGPoint, size: CGFloat = 12, weight: Font.Weight = .heavy, alpha: Double = 1, anchor: UnitPoint = .center, color: Color = fg) {
        guard alpha > 0 else { return }
        if TRANSPARENT {
            let r = c.resolve(Text(s).font(.system(size: size, weight: weight, design: .default)))
            let sz = r.measure(in: CGSize(width: W, height: H))
            let x0 = p.x - sz.width * anchor.x
            let pill = CGRect(x: x0 - 11, y: p.y - sz.height / 2 - 5, width: sz.width + 22, height: sz.height + 10)
            // Captions peak at 70–85 % opacity over the navy; on their own pill they show at full strength.
            var g = c; g.opacity = min(1, alpha / 0.7)
            g.fill(rr(pill, pill.height / 2), with: .color(glass(0.06)))
            g.draw(Text(s).font(.system(size: size, weight: weight, design: .default)).foregroundColor(color), at: p, anchor: anchor)
        } else {
            text(s, p, size: size, weight: weight, color: color.opacity(alpha), anchor: anchor)
        }
    }

    mutating func background() {
        // The tour's stage gradient, so the clip blends into the stage around it.
        let stops = DARK ? [hex(0x4A2638), hex(0x2A1520), hex(0x160A10)] : [hex(0xF9D9C6), hex(0xF3C3B4), hex(0xE8B8C6)]
        c.fill(Path(CGRect(x: 0, y: 0, width: W, height: H)), with: .linearGradient(Gradient(colors: stops), startPoint: .zero, endPoint: CGPoint(x: W, y: H)))
    }

    /// A glassy Mac window with traffic lights and a title.
    mutating func window(_ r: CGRect, title: String) {
        if TRANSPARENT || !DARK { var g = c; g.addFilter(.shadow(color: shade(0.35), radius: 16, y: 8)); g.fill(rr(r, 12), with: .color(glass(0.08))) }
        else { c.fill(rr(r, 12), with: .color(.white.opacity(0.08))) }
        let rim = DARK ? [Color.white.opacity(0.35), .white.opacity(0.06)] : [Color.white, ink.opacity(0.1)]
        c.stroke(rr(r, 12), with: .linearGradient(Gradient(colors: rim), startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)), lineWidth: 1)
        for (i, col) in [Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)].enumerated() {
            c.fill(circle(CGPoint(x: r.minX + 16 + CGFloat(i) * 14, y: r.minY + 14), 4.5), with: .color(col))
        }
        text(title, CGPoint(x: r.midX, y: r.minY + 14), size: 11, weight: .bold, color: fg.opacity(0.75))
        c.fill(Path(CGRect(x: r.minX, y: r.minY + 28, width: r.width, height: 1)), with: .color(fg.opacity(0.08)))
    }

    /// The phone. `screen` draws inside its display. It has an Android-style punch-hole camera, since the
    /// clips name it "Pixel 8 Pro"; `island: true` draws an iPhone's Dynamic Island instead.
    mutating func phone(lit: Double = 1, island: Bool = false, _ screen: (inout D, CGRect) -> Void = { _, _ in }) {
        let body = CGRect(x: phoneC.x - 56, y: phoneC.y - 108, width: 112, height: 216)
        var g = c
        g.addFilter(.shadow(color: shade(0.5), radius: 16, y: 8))
        g.fill(rr(body, 22), with: .color(bezel))
        if DARK { c.stroke(rr(body, 22), with: .color(.white.opacity(0.35)), lineWidth: 1.5) }
        let scr = body.insetBy(dx: 6, dy: 6)
        c.fill(rr(scr, 17), with: .linearGradient(Gradient(colors: screenColors.map { $0.opacity(0.3 + 0.7 * lit) }), startPoint: CGPoint(x: scr.minX, y: scr.minY), endPoint: CGPoint(x: scr.maxX, y: scr.maxY)))
        if island { c.fill(rr(CGRect(x: phoneC.x - 15, y: scr.minY + 6, width: 30, height: 8), 4), with: .color(.black)) }
        else { c.fill(circle(CGPoint(x: phoneC.x, y: scr.minY + 10), 4), with: .color(.black)) }
        var inner = self
        inner.c.clip(to: rr(scr, 17))
        screen(&inner, scr)
    }

    /// Keyboard keys, styled like the website's keycaps: white with a warm peach bottom edge.
    /// They appear and disappear instantly (no fade): visible while `t` is in `from..<until`.
    /// While `press` is between 0 and 1 they turn coral and sink onto their edge.
    mutating func keys(_ ks: [String], at p: CGPoint, from: Double, until: Double = .infinity, press: Double) {
        guard t >= from && t < until else { return }
        let w: CGFloat = 46, gap: CGFloat = 8, edge: CGFloat = 5
        let total = CGFloat(ks.count) * w + CGFloat(ks.count - 1) * gap
        let down = press > 0 && press < 1
        let face = Color(red: 1, green: 1, blue: 1), side = Color(red: 0xE8 / 255, green: 0xCF / 255, blue: 0xC2 / 255)
        let ink = Color(red: 0x2B / 255, green: 0x18 / 255, blue: 0x22 / 255), blue = Color(red: 0xD4 / 255, green: 0x44 / 255, blue: 0x2A / 255)
        let blueSide = Color(red: 0xA8 / 255, green: 0x32 / 255, blue: 0x1A / 255)
        for (i, k) in ks.enumerated() {
            let x = p.x - total / 2 + CGFloat(i) * (w + gap)
            let sink: CGFloat = down ? edge - 1.5 : 0
            let top = CGRect(x: x, y: p.y - w / 2 - edge / 2 + sink, width: w, height: w)
            let base = CGRect(x: x, y: p.y - w / 2 - edge / 2 + edge, width: w, height: w)
            var g = c
            g.addFilter(.shadow(color: Color(red: 0.17, green: 0.06, blue: 0.1).opacity(down ? 0.3 : 0.4), radius: down ? 3 : 6, y: down ? 2 : 4))
            g.fill(rr(base, w * 0.22), with: .color(down ? blueSide : side))
            c.fill(rr(top, w * 0.22), with: .color(down ? blue : face))
            c.draw(Text(k).font(.system(size: 21, weight: .bold, design: .default)).foregroundColor(down ? .white : ink), at: CGPoint(x: top.midX, y: top.midY))
        }
    }

    /// A file tile: coloured rounded square with a symbol and an optional name below.
    mutating func file(_ sym: String, _ col: Color, at p: CGPoint, size: CGFloat = 40, name: String? = nil, selected: Double = 0) {
        if selected > 0 {
            c.fill(rr(CGRect(x: p.x - size / 2 - 7, y: p.y - size / 2 - 6, width: size + 14, height: size + (name == nil ? 12 : 30)), 8), with: .color(brandA.opacity(0.55 * selected)))
        }
        var g = c
        g.addFilter(.shadow(color: col.opacity(0.5), radius: 6))
        g.fill(rr(CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), size * 0.24), with: .linearGradient(Gradient(colors: [col.opacity(0.95), col.opacity(0.7)]), startPoint: CGPoint(x: p.x, y: p.y - size / 2), endPoint: CGPoint(x: p.x, y: p.y + size / 2)))
        if let s = c.resolveSymbol(id: sym) {
            var h = c
            h.translateBy(x: p.x, y: p.y)
            h.scaleBy(x: size / 40, y: size / 40)
            h.draw(s, at: .zero)
        }
        if let name {
            // A name over the selection highlight or a window stays plain; one floating free gets a pill when transparent.
            if selected > 0 { text(name, CGPoint(x: p.x, y: p.y + size / 2 + 10), size: 9.5, weight: .semibold, color: .white.opacity(0.85)) }
            else { caption(name, CGPoint(x: p.x, y: p.y + size / 2 + 10), size: 9.5, weight: .semibold, alpha: 0.85) }
        }
    }

    /// A trail of dots behind something flying along a curve.
    mutating func trail(_ a: CGPoint, _ ctrl: CGPoint, _ b: CGPoint, _ u: Double, color: Color = brandB) {
        guard u > 0 && u < 1 else { return }
        for i in 0..<14 {
            let uu = u - Double(i) * 0.02
            guard uu > 0 else { continue }
            c.fill(circle(bez(a, ctrl, b, uu), 4 * (1 - Double(i) / 14) + 0.5), with: .color((i % 3 == 0 ? pink : color).opacity(0.8 * (1 - Double(i) / 14))))
        }
    }

    mutating func check(at p: CGPoint, k: Double, r: CGFloat = 16) {
        guard k > 0 else { return }
        let rr_ = r * back(k)
        var g = c
        g.addFilter(.shadow(color: green.opacity(0.8), radius: 10))
        g.fill(circle(p, rr_), with: .color(green))
        var path = Path()
        path.move(to: CGPoint(x: p.x - rr_ * 0.42, y: p.y)); path.addLine(to: CGPoint(x: p.x - rr_ * 0.1, y: p.y + rr_ * 0.32)); path.addLine(to: CGPoint(x: p.x + rr_ * 0.45, y: p.y - rr_ * 0.32))
        c.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    }

    /// A notification-style card at the top of the phone screen.
    mutating func phoneCard(_ scr: CGRect, k: Double, height: CGFloat = 44, _ content: (inout D, CGRect) -> Void) {
        guard k > 0 else { return }
        let y = scr.minY + 26 - 16 * (1 - easeOut(k))
        let r = CGRect(x: scr.minX + 6, y: y, width: scr.width - 12, height: height)
        var g = c
        g.opacity = k
        if !DARK { g.addFilter(.shadow(color: shade(0.3), radius: 4, y: 2)) }
        g.fill(rr(r, 10), with: .color(.white.opacity(0.9)))
        var inner = self
        inner.c.opacity = k
        content(&inner, r)
    }

    mutating func cursor(at p: CGPoint, click: Double = 0) {
        if click > 0 && click < 1 { c.stroke(circle(p, 6 + 14 * click), with: .color(fg.opacity(0.7 * (1 - click))), lineWidth: 2) }
        var path = Path()
        path.move(to: p); path.addLine(to: CGPoint(x: p.x, y: p.y + 17)); path.addLine(to: CGPoint(x: p.x + 4.5, y: p.y + 13))
        path.addLine(to: CGPoint(x: p.x + 8, y: p.y + 20)); path.addLine(to: CGPoint(x: p.x + 11, y: p.y + 18.5))
        path.addLine(to: CGPoint(x: p.x + 7.5, y: p.y + 12)); path.addLine(to: CGPoint(x: p.x + 13, y: p.y + 12)); path.closeSubpath()
        var g = c
        g.addFilter(.shadow(color: .black.opacity(0.5), radius: 3, y: 1))
        g.fill(path, with: .color(.black))
        c.stroke(path, with: .color(.white), lineWidth: 1.2)
    }
}

// MARK: - Scenes (page 1)

typealias Scene = (inout D) -> Void

let macWin = CGRect(x: 30, y: 46, width: 400, height: 230)
let keysAt = CGPoint(x: macWin.midX, y: 318)

func finderScene(_ d: inout D) {
    let t = d.t
    d.window(macWin, title: "Downloads")
    let names = ["Trip.jpg", "Invoice.pdf", "Beach.jpg", "Notes.txt", "Song.m4a", "Plan.key"]
    let syms = ["photo", "doc", "photo", "text", "music", "doc"]
    let cols = [brandB, orange, Color(red: 1, green: 0.76, blue: 0.64), Color(red: 0.66, green: 0.6, blue: 0.62), pink, Color(red: 0.62, green: 0.3, blue: 0.5)]
    let selected = [0, 2]
    let fly = seg(t, 1.75, 2.55)
    for i in 0..<6 {
        let p = CGPoint(x: macWin.minX + 70 + CGFloat(i % 3) * 130, y: macWin.minY + 82 + CGFloat(i / 3) * 90)
        let isSel = selected.contains(i)
        let sel = isSel ? (i == 0 ? seg(t, 0.45, 0.55) : seg(t, 0.85, 0.95)) : 0
        d.file(syms[i], cols[i], at: p, name: names[i], selected: sel * (fly > 0 ? 1 - fly : 1))
    }
    let trip = CGPoint(x: macWin.minX + 76, y: macWin.minY + 88), beach = CGPoint(x: macWin.minX + 336, y: macWin.minY + 88)
    let curPos = t < 0.6 ? lerp(CGPoint(x: macWin.minX + 220, y: macWin.minY + 200), trip, easeInOut(seg(t, 0.15, 0.45)))
                         : lerp(trip, beach, easeInOut(seg(t, 0.6, 0.85)))
    d.cursor(at: curPos, click: t < 0.6 ? seg(t, 0.45, 0.65) : seg(t, 0.85, 1.05))
    d.keys(["⌃", "⌘", "P"], at: keysAt, from: 1.05, press: seg(t, 1.4, 1.75))
    d.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.55, 2.8)) { e, r in
            e.file("photo", brandB, at: CGPoint(x: r.minX + 20, y: r.midY), size: 26)
            e.text("2 photos", CGPoint(x: r.minX + 38, y: r.midY - 7), size: 10, weight: .bold, color: .black, anchor: .leading)
            e.text("from Mac", CGPoint(x: r.minX + 38, y: r.midY + 7), size: 8.5, weight: .medium, color: .black.opacity(0.6), anchor: .leading)
        }
    }
    for (j, i) in selected.enumerated() {
        let a = CGPoint(x: macWin.minX + 70 + CGFloat(i % 3) * 130, y: macWin.minY + 82 + CGFloat(i / 3) * 90)
        let b = CGPoint(x: phoneC.x, y: phoneC.y - 30)
        let ctrl = CGPoint(x: (a.x + b.x) / 2 + 40, y: 10)
        let u = easeInOut(clamp(fly * 1.15 - Double(j) * 0.15))
        if u > 0 && u < 1 {
            d.trail(a, ctrl, b, u)
            d.file(syms[i], cols[i], at: bez(a, ctrl, b, u), size: 40 * (1 - 0.4 * u))
        }
    }
    d.check(at: CGPoint(x: phoneC.x, y: phoneC.y + 40), k: seg(t, 2.7, 3.0))
}

func clipboardScene(_ d: inout D) {
    let t = d.t
    d.window(macWin, title: "Notes")
    let line = "Dinner at 7, Luigi's on 5th 🍝"
    d.text("Friday", CGPoint(x: macWin.minX + 22, y: macWin.minY + 56), size: 15, weight: .bold, anchor: .leading)
    let selW = 230 * easeOut(seg(t, 0.35, 0.85))
    if selW > 1 { d.c.fill(rr(CGRect(x: macWin.minX + 19, y: macWin.minY + 76, width: selW, height: 22), 4), with: .color(brandA.opacity(0.7))) }
    d.text(line, CGPoint(x: macWin.minX + 22, y: macWin.minY + 87), size: 13, weight: .medium, anchor: .leading, rounded: false)
    d.text("Bring the tickets", CGPoint(x: macWin.minX + 22, y: macWin.minY + 115), size: 13, weight: .medium, color: fg.opacity(0.6), anchor: .leading, rounded: false)
    d.text("Call mum on Sunday", CGPoint(x: macWin.minX + 22, y: macWin.minY + 139), size: 13, weight: .medium, color: fg.opacity(0.6), anchor: .leading, rounded: false)
    d.keys(["⌘", "C"], at: CGPoint(x: keysAt.x - 70, y: keysAt.y), from: 0.9, until: 1.5, press: seg(t, 1.1, 1.4))
    if t > 1.2 && t < 1.8 { d.caption("Copied", CGPoint(x: keysAt.x + 10, y: keysAt.y), size: 12, weight: .bold, alpha: 0.8 * (1 - seg(t, 1.5, 1.8)), anchor: .leading) }
    d.keys(["⌃", "⌘", "V"], at: keysAt, from: 1.7, press: seg(t, 2.0, 2.3))
    let a = CGPoint(x: macWin.minX + 135, y: macWin.minY + 87), b = CGPoint(x: phoneC.x, y: phoneC.y - 50)
    let ctrl = CGPoint(x: 420, y: 20)
    let u = easeInOut(seg(t, 2.3, 2.95))
    d.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.95, 3.15), height: 52) { e, r in
            e.text("From your Mac", CGPoint(x: r.minX + 8, y: r.minY + 11), size: 8, weight: .bold, color: brandA, anchor: .leading)
            e.text("Dinner at 7,", CGPoint(x: r.minX + 8, y: r.minY + 26), size: 9.5, weight: .bold, color: .black, anchor: .leading)
            e.text("Luigi's on 5th 🍝", CGPoint(x: r.minX + 8, y: r.minY + 40), size: 9.5, weight: .bold, color: .black, anchor: .leading)
        }
    }
    if u > 0 && u < 1 {
        d.trail(a, ctrl, b, u)
        let p = bez(a, ctrl, b, u)
        d.c.fill(rr(CGRect(x: p.x - 32, y: p.y - 12, width: 64, height: 24), 12), with: .color(brandA))
        d.text("“Dinner…”", p, size: 10, weight: .bold, color: .white)
    }
}

func browserScene(_ d: inout D) {
    let t = d.t
    d.window(macWin, title: "")
    let bar = CGRect(x: macWin.minX + 70, y: macWin.minY + 6, width: 260, height: 18)
    d.c.fill(rr(bar, 9), with: .color(fg.opacity(DARK ? 0.12 : 0.07)))
    let pulse = seg(t, 1.3, 1.6) * (1 - seg(t, 1.9, 2.2))
    if pulse > 0 { d.c.stroke(rr(bar.insetBy(dx: -2, dy: -2), 10), with: .color(brandB.opacity(pulse)), lineWidth: 2) }
    d.text("apple.com/macbook-pro", CGPoint(x: bar.midX, y: bar.midY), size: 10, weight: .medium, color: fg.opacity(0.85), rounded: false)
    // page content
    d.c.fill(rr(CGRect(x: macWin.minX + 20, y: macWin.minY + 44, width: 360, height: 90), 10), with: .linearGradient(Gradient(colors: [Color(red: 0.42, green: 0.2, blue: 0.31), Color(red: 0.17, green: 0.1, blue: 0.13)]), startPoint: CGPoint(x: 0, y: macWin.minY + 44), endPoint: CGPoint(x: 0, y: macWin.minY + 134)))
    d.text("MacBook Pro", CGPoint(x: macWin.midX, y: macWin.minY + 80), size: 20, weight: .bold, color: .white)
    d.text("A work of power.", CGPoint(x: macWin.midX, y: macWin.minY + 104), size: 11, weight: .medium, color: .white.opacity(0.7))
    for i in 0..<3 { d.c.fill(rr(CGRect(x: macWin.minX + 20 + CGFloat(i) * 124, y: macWin.minY + 148, width: 112, height: 64), 8), with: .color(fg.opacity(0.07))) }
    d.keys(["⌃", "⌘", "L"], at: keysAt, from: 0.7, press: seg(t, 1.05, 1.4))
    let a = CGPoint(x: bar.midX, y: bar.midY), b = CGPoint(x: phoneC.x, y: phoneC.y - 40)
    let ctrl = CGPoint(x: 470, y: 0)
    let u = easeInOut(seg(t, 1.5, 2.25))
    d.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.25, 2.5), height: 74) { e, r in
            e.c.fill(rr(CGRect(x: r.minX + 5, y: r.minY + 5, width: r.width - 10, height: 34), 6), with: .linearGradient(Gradient(colors: [Color(red: 0.42, green: 0.2, blue: 0.31), Color(red: 0.17, green: 0.1, blue: 0.13)]), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.minY + 40)))
            e.text("MacBook Pro", CGPoint(x: r.midX, y: r.minY + 22), size: 9, weight: .bold, color: .white)
            e.text("MacBook Pro", CGPoint(x: r.minX + 7, y: r.minY + 50), size: 9, weight: .bold, color: .black, anchor: .leading)
            e.text("apple.com", CGPoint(x: r.minX + 7, y: r.minY + 63), size: 8, weight: .medium, color: .black.opacity(0.55), anchor: .leading)
        }
    }
    if u > 0 && u < 1 {
        d.trail(a, ctrl, b, u)
        let p = bez(a, ctrl, b, u)
        d.c.fill(rr(CGRect(x: p.x - 40, y: p.y - 11, width: 80, height: 22), 11), with: .color(brandA))
        d.text("🔗 apple.com", p, size: 10, weight: .bold, color: .white)
    }
    d.check(at: CGPoint(x: phoneC.x, y: phoneC.y + 50), k: seg(t, 2.5, 2.8))
}

func shareScene(_ d: inout D) {
    let t = d.t
    d.window(macWin, title: "Photos")
    let photo = CGRect(x: macWin.minX + 30, y: macWin.minY + 48, width: 150, height: 110)
    d.c.fill(rr(photo, 8), with: .linearGradient(Gradient(colors: [orange, pink, Color(red: 0.62, green: 0.3, blue: 0.5)]), startPoint: CGPoint(x: photo.minX, y: photo.minY), endPoint: CGPoint(x: photo.maxX, y: photo.maxY)))
    d.c.fill(circle(CGPoint(x: photo.maxX - 36, y: photo.minY + 30), 14), with: .color(Color(red: 1, green: 0.9, blue: 0.6)))
    var hill = Path(); hill.move(to: CGPoint(x: photo.minX, y: photo.maxY)); hill.addQuadCurve(to: CGPoint(x: photo.maxX, y: photo.maxY - 10), control: CGPoint(x: photo.midX, y: photo.minY + 40)); hill.addLine(to: CGPoint(x: photo.maxX, y: photo.maxY)); hill.closeSubpath()
    var hc = d.c; hc.clip(to: rr(photo, 8)); hc.fill(hill, with: .color(Color(red: 0.35, green: 0.17, blue: 0.3).opacity(0.85)))
    for i in 0..<2 { d.c.fill(rr(CGRect(x: macWin.minX + 200 + CGFloat(i) * 92, y: macWin.minY + 48, width: 80, height: 110), 8), with: .color(fg.opacity(0.07))) }
    let cur = lerp(CGPoint(x: macWin.minX + 330, y: macWin.minY + 200), CGPoint(x: photo.midX + 10, y: photo.midY), easeInOut(seg(t, 0.25, 0.8)))
    let menuK = seg(t, 0.95, 1.15) * (1 - seg(t, 2.0, 2.15))
    let menuOrigin = CGPoint(x: photo.midX + 14, y: photo.midY + 4)
    let items = ["Copy Photo", "Share…", "Send to My Phone"]
    let hover = seg(t, 1.35, 1.6)
    let cur2 = lerp(cur, CGPoint(x: menuOrigin.x + 60, y: menuOrigin.y + 66), easeInOut(seg(t, 1.25, 1.6)))
    if menuK > 0 {
        let r = CGRect(x: menuOrigin.x, y: menuOrigin.y, width: 170, height: 86)
        var g = d.c
        g.opacity = menuK
        g.addFilter(.shadow(color: shade(0.5), radius: 10, y: 4))
        g.fill(rr(r, 9), with: .color(sheet))
        var h = d.c; h.opacity = menuK
        h.stroke(rr(r, 9), with: .color(fg.opacity(DARK ? 0.2 : 0.1)), lineWidth: 1)
        for (i, it) in items.enumerated() {
            let row = CGRect(x: r.minX + 5, y: r.minY + 5 + CGFloat(i) * 25, width: r.width - 10, height: 24)
            if i == 2 && hover > 0 { h.fill(rr(row, 6), with: .linearGradient(Gradient(colors: [brandA.opacity(hover), brandB.opacity(hover)]), startPoint: CGPoint(x: row.minX, y: 0), endPoint: CGPoint(x: row.maxX, y: 0))) }
            h.draw(Text(it).font(.system(size: 11.5, weight: i == 2 ? .bold : .medium)).foregroundColor(i == 2 && hover > 0.5 ? .white : fg), at: CGPoint(x: row.minX + 10, y: row.midY), anchor: .leading)
        }
    }
    let a = CGPoint(x: photo.midX, y: photo.midY), b = CGPoint(x: phoneC.x, y: phoneC.y)
    let ctrl = CGPoint(x: 400, y: 10)
    let u = easeInOut(seg(t, 2.1, 2.85))
    d.phone { dd, scr in
        let k = seg(t, 2.85, 3.1)
        if k > 0 {
            let pr = CGRect(x: scr.minX + 6, y: scr.midY - 50, width: scr.width - 12, height: 100)
            var g = dd.c; g.opacity = k
            g.fill(rr(pr, 8), with: .linearGradient(Gradient(colors: [orange, pink, Color(red: 0.62, green: 0.3, blue: 0.5)]), startPoint: CGPoint(x: pr.minX, y: pr.minY), endPoint: CGPoint(x: pr.maxX, y: pr.maxY)))
            g.fill(circle(CGPoint(x: pr.maxX - 22, y: pr.minY + 22), 9), with: .color(Color(red: 1, green: 0.9, blue: 0.6)))
        }
    }
    if u > 0 && u < 1 {
        d.trail(a, ctrl, b, u)
        let p = bez(a, ctrl, b, u)
        let s = 1 - 0.55 * u
        d.c.fill(rr(CGRect(x: p.x - 50 * s, y: p.y - 36 * s, width: 100 * s, height: 72 * s), 8 * s), with: .linearGradient(Gradient(colors: [orange, pink]), startPoint: CGPoint(x: p.x - 50, y: p.y), endPoint: CGPoint(x: p.x + 50, y: p.y)))
    }
    d.cursor(at: t < 1.25 ? cur : cur2, click: t < 1.25 ? seg(t, 0.85, 1.1) : seg(t, 1.75, 2.0))
    d.check(at: CGPoint(x: phoneC.x, y: phoneC.y + 70), k: seg(t, 3.0, 3.25))
}

func launcherScene(_ d: inout D) {
    let t = d.t
    let bar = CGRect(x: 40, y: 92, width: 380, height: 150)
    let k = seg(t, 0.15, 0.4)
    var g = d.c
    g.opacity = k
    g.addFilter(.shadow(color: shade(0.5), radius: 18, y: 8))
    g.fill(rr(bar, 14), with: .color(sheet.opacity(0.97)))
    d.c.stroke(rr(bar, 14), with: .color(fg.opacity((DARK ? 0.25 : 0.1) * k)), lineWidth: 1)
    let query = "send clipboard"
    let n = Int(Double(query.count) * seg(t, 0.5, 1.4))
    let typed = String(query.prefix(n))
    if let mg = d.c.resolveSymbol(id: "search") { var g2 = d.c; g2.opacity = 0.6 * k; g2.draw(mg, at: CGPoint(x: bar.minX + 20, y: bar.minY + 26)) }
    d.text(typed.isEmpty ? "Search…" : typed, CGPoint(x: bar.minX + 38, y: bar.minY + 26), size: 16, weight: .medium, color: fg.opacity((typed.isEmpty ? 0.4 : 1) * k), anchor: .leading, rounded: false)
    if t > 0.5 && t < 1.5 && Int(t * 4) % 2 == 0 { d.c.fill(Path(CGRect(x: bar.minX + 40 + CGFloat(n) * 8.6, y: bar.minY + 17, width: 1.5, height: 18)), with: .color(fg.opacity(k))) }
    d.c.fill(Path(CGRect(x: bar.minX, y: bar.minY + 50, width: bar.width, height: 1)), with: .color(fg.opacity(0.1 * k)))
    let res = seg(t, 1.2, 1.4)
    if res > 0 {
        let row = CGRect(x: bar.minX + 8, y: bar.minY + 60, width: bar.width - 16, height: 36)
        d.c.fill(rr(row, 9), with: .linearGradient(Gradient(colors: [brandA.opacity(res), brandB.opacity(res)]), startPoint: CGPoint(x: row.minX, y: 0), endPoint: CGPoint(x: row.maxX, y: 0)))
        d.c.stroke(circle(CGPoint(x: row.minX + 20, y: row.midY), 8), with: .color(.white.opacity(res)), lineWidth: 2.5)
        d.text("Send Clipboard", CGPoint(x: row.minX + 38, y: row.midY), size: 13, weight: .bold, color: .white.opacity(res), anchor: .leading)
        d.text("Ramsha", CGPoint(x: row.maxX - 12, y: row.midY), size: 11, weight: .semibold, color: .white.opacity(0.8 * res), anchor: .trailing)
        let row2 = CGRect(x: bar.minX + 8, y: bar.minY + 102, width: bar.width - 16, height: 36)
        d.text("Send Browser Tab", CGPoint(x: row2.minX + 38, y: row2.midY), size: 13, weight: .medium, color: fg.opacity(0.6 * res), anchor: .leading)
        d.text("Ramsha", CGPoint(x: row2.maxX - 12, y: row2.midY), size: 11, weight: .semibold, color: fg.opacity(0.45 * res), anchor: .trailing)
    }
    d.keys(["↩"], at: CGPoint(x: bar.midX, y: 300), from: 1.6, press: seg(t, 1.85, 2.15))
    d.text("Also works with Siri and Shortcuts", CGPoint(x: bar.midX, y: 340), size: 11, weight: .semibold, color: fg.opacity(0.55 * seg(t, 2.4, 2.8)))
    let a = CGPoint(x: bar.minX + 120, y: bar.minY + 78), b = CGPoint(x: phoneC.x, y: phoneC.y - 50)
    let ctrl = CGPoint(x: 440, y: 20)
    let u = easeInOut(seg(t, 2.15, 2.85))
    d.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.85, 3.05), height: 52) { e, r in
            e.text("From your Mac", CGPoint(x: r.minX + 8, y: r.minY + 11), size: 8, weight: .bold, color: brandA, anchor: .leading)
            e.text("Dinner at 7,", CGPoint(x: r.minX + 8, y: r.minY + 26), size: 9.5, weight: .bold, color: .black, anchor: .leading)
            e.text("Luigi's on 5th 🍝", CGPoint(x: r.minX + 8, y: r.minY + 40), size: 9.5, weight: .bold, color: .black, anchor: .leading)
        }
    }
    if u > 0 && u < 1 {
        d.trail(a, ctrl, b, u)
        let p = bez(a, ctrl, b, u)
        d.c.fill(rr(CGRect(x: p.x - 32, y: p.y - 12, width: 64, height: 24), 12), with: .color(brandA))
        d.text("“Dinner…”", p, size: 10, weight: .bold, color: .white)
    }
}

// MARK: - Helpers (pages 2–3)

extension D {
    /// A dropdown menu-bar panel (Ramsha's), anchored under the little Ramsha logo at the top.
    mutating func panel(_ r: CGRect, k: Double) {
        guard k > 0 else { return }
        var g = c
        g.opacity = k
        g.addFilter(.shadow(color: shade(0.45), radius: 14, y: 6))
        g.fill(rr(r, 12), with: .color(sheet.opacity(0.97)))
        var h = c; h.opacity = k
        h.stroke(rr(r, 12), with: .color(fg.opacity(DARK ? 0.22 : 0.1)), lineWidth: 1)
        let head = CGRect(x: r.minX + 8, y: r.minY + 8, width: r.width - 16, height: 34)
        h.fill(rr(head, 9), with: .color(inkCard))
        h.fill(circle(CGPoint(x: head.minX + 14, y: head.midY), 3.5), with: .color(hex(0x5AD39B)))
        h.draw(Text("Pixel 8 Pro").font(.system(size: 12, weight: .bold, design: .default)).foregroundColor(hex(0xFFEFE6)), at: CGPoint(x: head.minX + 24, y: head.midY), anchor: .leading)
    }

    mutating func menuBarQ(at p: CGPoint, glow: Double = 0) {
        // Transparent: just the menu bar item, not a stripe across the whole clip.
        if TRANSPARENT { c.fill(rr(CGRect(x: p.x - 44, y: 0, width: 88, height: 22), 11), with: .color(glass(0.04))) }
        else { c.fill(Path(CGRect(x: 0, y: 0, width: W, height: 22)), with: .color(DARK ? .black.opacity(0.35) : .white.opacity(0.45))) }
        if glow > 0 { c.fill(circle(p, 14), with: .color(brandB.opacity(0.45 * glow))) }
        // Ramsha's menu bar glyph, the ر with its echo, tinted like a template image.
        if let glyph {
            let box = CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)
            c.drawLayer { l in
                l.draw(Image(nsImage: glyph), in: box)
                l.blendMode = .sourceIn
                l.fill(Path(box), with: .color(fg))
            }
        }
    }
}

/// The real menu bar glyph from Resources, found next to this script.
let glyph: NSImage? = {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("Resources/RamshaGlyph-idleTemplate@2x.png")
    guard let image = NSImage(contentsOf: url) else { print("No menu bar glyph at", url.path); return nil }
    return image
}()

extension D {
    mutating func row(_ r: CGRect, icon: String, color: Color, title: String, sub: String, alpha: Double = 1, trailing: String? = nil, highlight: Double = 0) {
        guard alpha > 0 else { return }
        var g = c; g.opacity = alpha
        g.fill(rr(r, 8), with: .color(highlight > 0 ? brandA.opacity(0.35 * highlight + 0.06) : fg.opacity(0.06)))
        g.fill(circle(CGPoint(x: r.minX + 15, y: r.midY), 9), with: .color(color.opacity(0.25)))
        g.draw(Text(icon).font(.system(size: 10, weight: .bold)).foregroundColor(color), at: CGPoint(x: r.minX + 15, y: r.midY))
        g.draw(Text(title).font(.system(size: 10.5, weight: .bold, design: .default)).foregroundColor(fg), at: CGPoint(x: r.minX + 30, y: r.midY - 6), anchor: .leading)
        g.draw(Text(sub).font(.system(size: 8.5, weight: .medium, design: .default)).foregroundColor(fg.opacity(0.6)), at: CGPoint(x: r.minX + 30, y: r.midY + 7), anchor: .leading)
        if let trailing { g.draw(Text(trailing).font(.system(size: 12, weight: .bold)).foregroundColor(fg.opacity(0.85)), at: CGPoint(x: r.maxX - 14, y: r.midY)) }
    }

    /// A tablet, for "more than one device".
    mutating func tablet(at p: CGPoint, _ screen: (inout D, CGRect) -> Void = { _, _ in }) {
        let body = CGRect(x: p.x - 70, y: p.y - 52, width: 140, height: 104)
        var g = c
        g.addFilter(.shadow(color: shade(0.5), radius: 14, y: 6))
        g.fill(rr(body, 14), with: .color(bezel))
        if DARK { c.stroke(rr(body, 14), with: .color(.white.opacity(0.35)), lineWidth: 1.5) }
        let scr = body.insetBy(dx: 7, dy: 7)
        c.fill(rr(scr, 9), with: .linearGradient(Gradient(colors: screenColors), startPoint: CGPoint(x: scr.minX, y: scr.minY), endPoint: CGPoint(x: scr.maxX, y: scr.maxY)))
        var inner = self
        inner.c.clip(to: rr(scr, 9))
        screen(&inner, scr)
    }

    mutating func photoTile(_ r: CGRect, alpha: Double = 1) {
        var g = c; g.opacity = alpha
        g.fill(rr(r, 6), with: .linearGradient(Gradient(colors: [orange, pink, Color(red: 0.62, green: 0.3, blue: 0.5)]), startPoint: CGPoint(x: r.minX, y: r.minY), endPoint: CGPoint(x: r.maxX, y: r.maxY)))
        g.fill(circle(CGPoint(x: r.maxX - r.width * 0.25, y: r.minY + r.height * 0.28), r.width * 0.1), with: .color(Color(red: 1, green: 0.9, blue: 0.6)))
    }
}

let qAt = CGPoint(x: 360, y: 11)

// MARK: - Scenes (page 2)

func waitingScene(_ d: inout D) {
    let t = d.t
    let wake = seg(t, 2.1, 2.4)
    d.menuBarQ(at: qAt, glow: seg(t, 1.3, 1.5) * (1 - seg(t, 1.7, 2.0)))
    d.window(CGRect(x: 30, y: 60, width: 220, height: 160), title: "Downloads")
    let src = CGPoint(x: 140, y: 140)
    d.file("photo", brandB, at: src, name: "Trip.jpg", selected: 1 - seg(t, 0.9, 1.0))
    d.keys(["⌃", "⌘", "P"], at: CGPoint(x: 140, y: 300), from: 0.3, until: 1.2, press: seg(t, 0.6, 0.9))
    // to the waiting list
    let panelR = CGRect(x: 270, y: 30, width: 200, height: 124)
    let pk = seg(t, 1.0, 1.2)
    d.panel(panelR, k: pk)
    let rowR = CGRect(x: panelR.minX + 8, y: panelR.minY + 66, width: panelR.width - 16, height: 32)
    if pk > 0 {
        let back = seg(t, 2.45, 2.6)
        var g = d.c; g.opacity = pk * (1 - back)
        g.draw(Text("⏳ Waiting for your phone").font(.system(size: 10, weight: .bold, design: .default)).foregroundColor(amber), at: CGPoint(x: panelR.minX + 12, y: panelR.minY + 55), anchor: .leading)
        var b = d.c; b.opacity = pk * back
        b.draw(Text("Your phone is back").font(.system(size: 10, weight: .bold, design: .default)).foregroundColor(sentText), at: CGPoint(x: panelR.minX + 12, y: panelR.minY + 55), anchor: .leading)
    }
    let inList = seg(t, 1.45, 1.6) * (1 - seg(t, 2.45, 2.6))
    if inList > 0 { var dd = d; dd.c.opacity = pk; dd.row(rowR, icon: "↑", color: amber, title: "Trip.jpg", sub: "Goes when it's back", alpha: inList) }
    if pk > 0 && t > 2.6 { var g = d.c; g.opacity = pk; g.draw(Text("Sent ✓").font(.system(size: 10.5, weight: .bold, design: .default)).foregroundColor(sentText), at: CGPoint(x: rowR.midX, y: rowR.midY)) }
    let u1 = easeInOut(seg(t, 0.95, 1.45))
    if u1 > 0 && u1 < 1 { let p = bez(src, CGPoint(x: 230, y: 30), CGPoint(x: rowR.minX + 15, y: rowR.midY), u1); d.trail(src, CGPoint(x: 230, y: 30), CGPoint(x: rowR.minX + 15, y: rowR.midY), u1, color: amber); d.file("photo", brandB, at: p, size: 40 * (1 - 0.5 * u1)) }
    // phone wakes
    d.phone(lit: 0.25 + 0.75 * wake) { dd, scr in
        if wake < 1 { dd.text("😴", CGPoint(x: scr.midX, y: scr.midY - 10), size: 26, color: fg.opacity(1 - wake)); dd.text("Asleep", CGPoint(x: scr.midX, y: scr.midY + 18), size: 10, weight: .bold, color: fg.opacity(0.7 * (1 - wake))) }
        if wake > 0 { dd.text("LocalSend", CGPoint(x: scr.midX, y: scr.maxY - 18), size: 9, weight: .bold, color: fg.opacity(0.7 * wake)) }
        dd.phoneCard(scr, k: seg(t, 3.0, 3.2)) { e, r in
            e.file("photo", brandB, at: CGPoint(x: r.minX + 20, y: r.midY), size: 26)
            e.text("Trip.jpg", CGPoint(x: r.minX + 38, y: r.midY), size: 10, weight: .bold, color: .black, anchor: .leading)
        }
    }
    let u2 = easeInOut(seg(t, 2.45, 3.0))
    let a2 = CGPoint(x: rowR.minX + 15, y: rowR.midY), b2 = CGPoint(x: phoneC.x, y: phoneC.y - 50)
    if u2 > 0 && u2 < 1 { d.trail(a2, CGPoint(x: 520, y: 40), b2, u2); d.file("photo", brandB, at: bez(a2, CGPoint(x: 520, y: 40), b2, u2), size: 24) }
    d.check(at: CGPoint(x: phoneC.x, y: phoneC.y + 40), k: seg(t, 3.1, 3.35))
}

func sendAgainScene(_ d: inout D) {
    let t = d.t
    d.menuBarQ(at: qAt, glow: seg(t, 0.2, 0.4) * (1 - seg(t, 0.6, 0.9)))
    let panelR = CGRect(x: 220, y: 30, width: 240, height: 170)
    let pk = seg(t, 0.35, 0.6)
    d.panel(panelR, k: pk)
    if pk > 0 { var g = d.c; g.opacity = pk; g.draw(Text("Recent").font(.system(size: 10, weight: .bold, design: .default)).foregroundColor(coralText), at: CGPoint(x: panelR.minX + 12, y: panelR.minY + 55), anchor: .leading) }
    let names = [("Invoice.pdf", "Pixel 8 Pro · 2 h ago"), ("Trip.jpg", "Pixel 8 Pro · yesterday"), ("apple.com", "Pixel 8 Pro · Monday")]
    let hover = seg(t, 1.1, 1.3)
    for (i, n) in names.enumerated() {
        let r = CGRect(x: panelR.minX + 8, y: panelR.minY + 66 + CGFloat(i) * 33, width: panelR.width - 16, height: 30)
        var dd = d; dd.c.opacity = pk
        dd.row(r, icon: "↑", color: brandB, title: n.0, sub: n.1, trailing: "↻", highlight: i == 0 ? hover : 0)
    }
    let target = CGPoint(x: panelR.maxX - 22, y: panelR.minY + 81)
    let cur = lerp(CGPoint(x: 120, y: 280), target, easeInOut(seg(t, 0.6, 1.2)))
    let a = CGPoint(x: panelR.minX + 60, y: panelR.minY + 81), b = CGPoint(x: phoneC.x, y: phoneC.y - 30)
    let ctrl = CGPoint(x: 520, y: 30)
    let u = easeInOut(seg(t, 1.6, 2.3))
    d.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.3, 2.5)) { e, r in
            e.file("doc", orange, at: CGPoint(x: r.minX + 20, y: r.midY), size: 26)
            e.text("Invoice.pdf", CGPoint(x: r.minX + 38, y: r.midY), size: 9.5, weight: .bold, color: .black, anchor: .leading)
        }
    }
    if u > 0 && u < 1 { d.trail(a, ctrl, b, u); d.file("doc", orange, at: bez(a, ctrl, b, u), size: 30) }
    d.cursor(at: cur, click: seg(t, 1.3, 1.55))
    d.check(at: CGPoint(x: phoneC.x, y: phoneC.y + 40), k: seg(t, 2.4, 2.65))
    d.caption("Again, in one click", CGPoint(x: 140, y: 330), size: 12, weight: .bold, alpha: 0.7 * seg(t, 1.6, 2.0))
}

func smallerScene(_ d: inout D) {
    let t = d.t
    let shrink = easeInOut(seg(t, 0.6, 1.6))
    let w = 220 - 120 * shrink, h = 160 - 87 * shrink
    let c0 = CGPoint(x: 210, y: 170)
    let flyU = easeInOut(seg(t, 2.2, 2.9))
    let a = c0, b = CGPoint(x: phoneC.x, y: phoneC.y), ctrl = CGPoint(x: 420, y: 20)
    if flyU < 1 {
        let p = flyU > 0 ? bez(a, ctrl, b, flyU) : c0
        let s = 1 - 0.3 * flyU
        if flyU > 0 { d.trail(a, ctrl, b, flyU) }
        d.photoTile(CGRect(x: p.x - w * s / 2, y: p.y - h * s / 2, width: w * s, height: h * s))
        if flyU == 0 {
            let mb = 24 - (24 - 3.1) * shrink
            let label = String(format: "%.1f MB", mb)
            d.c.fill(rr(CGRect(x: c0.x - 40, y: c0.y + h / 2 + 10, width: 80, height: 24), 12), with: .color(shrink > 0.95 ? green.opacity(0.9) : glass(0.15)))
            d.text(label, CGPoint(x: c0.x, y: c0.y + h / 2 + 22), size: 12, weight: .bold, color: shrink > 0.95 ? .white : fg)
        }
    }
    let chip = seg(t, 1.6, 1.9) * (1 - seg(t, 2.2, 2.4))
    if chip > 0 {
        let r = CGRect(x: c0.x - 82, y: c0.y - h / 2 - 40, width: 164, height: 26)
        var g = d.c; g.opacity = chip
        g.fill(rr(r, 13), with: .color(glass(0.14)))
        g.draw(Text("📍 Date and place kept").font(.system(size: 11, weight: .bold, design: .default)).foregroundColor(fg), at: CGPoint(x: r.midX, y: r.midY))
    }
    d.phone { dd, scr in
        let k = seg(t, 2.9, 3.1)
        if k > 0 { dd.photoTile(CGRect(x: scr.minX + 6, y: scr.midY - 45, width: scr.width - 12, height: 90), alpha: k) }
    }
    d.check(at: CGPoint(x: phoneC.x, y: phoneC.y + 70), k: seg(t, 3.0, 3.25))
    d.caption("Arrives in seconds", CGPoint(x: 210, y: 330), size: 12, weight: .bold, alpha: 0.7 * seg(t, 2.9, 3.2))
}

func zipScene(_ d: inout D) {
    let t = d.t
    let c0 = CGPoint(x: 210, y: 175)
    let suck = easeInOut(seg(t, 0.9, 1.6))
    let spread = easeOut(seg(t, 0.2, 0.8))
    let syms = ["photo", "doc", "text", "music"], cols = [brandB, orange, Color(red: 0.66, green: 0.6, blue: 0.62), pink]
    if suck < 1 {
        for i in 0..<12 {
            let ang = Double(i) / 12 * 2 * .pi
            let rad = 115 * spread
            let p = lerp(CGPoint(x: c0.x + cos(ang) * rad, y: c0.y + sin(ang) * rad * 0.7), c0, suck)
            d.file(syms[i % 4], cols[i % 4], at: p, size: 26 * (1 - 0.6 * suck))
        }
        d.caption("Vacation · 128 files", CGPoint(x: c0.x, y: 320), size: 12, weight: .bold, alpha: 0.75 * spread * (1 - suck))
    }
    // folder → zip
    let zipK = seg(t, 1.5, 1.8)
    let flyU = easeInOut(seg(t, 2.1, 2.8))
    let a = c0, b = CGPoint(x: phoneC.x, y: phoneC.y - 40), ctrl = CGPoint(x: 400, y: 20)
    let zp = flyU > 0 ? bez(a, ctrl, b, flyU) : c0
    if flyU < 1 {
        if flyU > 0 { d.trail(a, ctrl, b, flyU) }
        let s = (zipK > 0 ? back(zipK) : 1) * (1 - 0.5 * flyU)
        let r = CGRect(x: zp.x - 30 * s, y: zp.y - 36 * s, width: 60 * s, height: 72 * s)
        if zipK > 0 {
            var g = d.c
            g.addFilter(.shadow(color: brandB.opacity(0.6), radius: 10))
            g.fill(rr(r, 9 * s), with: .linearGradient(Gradient(colors: [Color(red: 0.62, green: 0.53, blue: 0.57), Color(red: 0.42, green: 0.33, blue: 0.38)]), startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
            for j in 0..<5 { d.c.fill(Path(CGRect(x: r.midX - 3 * s + (j % 2 == 0 ? 0 : 3 * s), y: r.minY + 6 * s + CGFloat(j) * 6 * s, width: 3 * s, height: 4 * s)), with: .color(.white.opacity(0.8))) }
            d.text("ZIP", CGPoint(x: r.midX, y: r.maxY - 14 * s), size: 12 * s, weight: .bold, color: .white)
        } else {
            // folder
            let f = CGRect(x: c0.x - 34, y: c0.y - 26, width: 68, height: 52)
            d.c.fill(rr(CGRect(x: f.minX, y: f.minY - 7, width: 28, height: 14), 4), with: .color(brandB.opacity(0.85)))
            d.c.fill(rr(f, 7), with: .color(brandB))
        }
        if flyU == 0 && zipK > 0 { d.caption("Vacation.zip", CGPoint(x: c0.x, y: c0.y + 52), size: 12, weight: .bold, alpha: zipK) }
    }
    d.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.8, 3.0), height: 66) { e, r in
            e.text("Vacation.zip", CGPoint(x: r.midX, y: r.minY + 14), size: 9.5, weight: .bold, color: .black)
            e.text("1 file", CGPoint(x: r.midX, y: r.minY + 27), size: 8.5, weight: .medium, color: .black.opacity(0.6))
            let br = CGRect(x: r.minX + 10, y: r.minY + 38, width: r.width - 20, height: 20)
            let tap = seg(t, 3.15, 3.35)
            e.c.fill(rr(br, 10), with: .color(tap > 0 ? green : brandA))
            e.text(tap > 0 ? "Saved ✓" : "Accept", CGPoint(x: br.midX, y: br.midY), size: 9.5, weight: .bold, color: .white)
        }
    }
    d.caption("One tap instead of 128", CGPoint(x: phoneC.x, y: 320), size: 11.5, weight: .bold, alpha: 0.75 * seg(t, 3.0, 3.3))
}

func multiDeviceScene(_ d: inout D) {
    let t = d.t
    d.window(CGRect(x: 20, y: 60, width: 210, height: 160), title: "Downloads")
    let src = CGPoint(x: 125, y: 140)
    d.file("doc", orange, at: src, name: "Slides.pdf", selected: 1 - seg(t, 1.0, 1.1))
    d.keys(["⌃", "⌘", "P"], at: CGPoint(x: 125, y: 276), from: 0.3, press: seg(t, 0.6, 0.95))
    let phoneP = CGPoint(x: 560, y: 120), tabP = CGPoint(x: 430, y: 260)
    // small phone
    var pd = d
    pd.c.translateBy(x: phoneP.x - phoneC.x * 0.7, y: phoneP.y - phoneC.y * 0.7)
    pd.c.scaleBy(x: 0.7, y: 0.7)
    pd.phone { dd, scr in
        dd.phoneCard(scr, k: seg(t, 2.0, 2.2)) { e, r in
            e.file("doc", orange, at: CGPoint(x: r.minX + 20, y: r.midY), size: 26)
            e.text("Slides.pdf", CGPoint(x: r.minX + 38, y: r.midY), size: 9.5, weight: .bold, color: .black, anchor: .leading)
        }
    }
    d.tablet(at: tabP) { dd, scr in
        let k = seg(t, 2.15, 2.35)
        if k > 0 {
            let r = CGRect(x: scr.minX + 10, y: scr.minY + 10, width: scr.width - 20, height: 30)
            var g = dd.c; g.opacity = k
            g.fill(rr(r, 7), with: .color(.white.opacity(0.9)))
            dd.c.opacity = k
            dd.file("doc", orange, at: CGPoint(x: r.minX + 16, y: r.midY), size: 20)
            dd.text("Slides.pdf", CGPoint(x: r.minX + 32, y: r.midY), size: 9.5, weight: .bold, color: .black, anchor: .leading)
        }
    }
    for (i, dst) in [CGPoint(x: phoneP.x, y: phoneP.y - 20), CGPoint(x: tabP.x, y: tabP.y - 10)].enumerated() {
        let ctrl = i == 0 ? CGPoint(x: 360, y: 20) : CGPoint(x: 300, y: 330)
        let u = easeInOut(seg(t, 1.0 + Double(i) * 0.1, 1.9 + Double(i) * 0.15))
        if u > 0 && u < 1 { d.trail(src, ctrl, dst, u, color: i == 0 ? brandB : violet); d.file("doc", orange, at: bez(src, ctrl, dst, u), size: 30) }
    }
    d.check(at: CGPoint(x: phoneP.x + 34, y: phoneP.y + 60), k: seg(t, 2.2, 2.45), r: 13)
    d.check(at: CGPoint(x: tabP.x + 62, y: tabP.y + 44), k: seg(t, 2.35, 2.6), r: 13)
    d.caption("All your devices at once", CGPoint(x: 125, y: 330), size: 12, weight: .bold, alpha: 0.7 * seg(t, 2.4, 2.8))
}

// MARK: - Scenes (page 3: phone → Mac)

func savesScene(_ d: inout D) {
    let t = d.t
    let win = CGRect(x: 30, y: 60, width: 330, height: 200)
    d.window(win, title: "Downloads")
    let olds = [("doc", orange, "Invoice.pdf"), ("music", pink, "Song.m4a")]
    for (i, o) in olds.enumerated() { d.file(o.0, o.1, at: CGPoint(x: win.minX + 160 + CGFloat(i) * 100, y: win.minY + 80), name: o.2) }
    let slot = CGPoint(x: win.minX + 60, y: win.minY + 80)
    d.phone { dd, scr in
        let k = seg(t, 0.2, 0.4) * (1 - seg(t, 1.0, 1.1))
        if k > 0 { dd.photoTile(CGRect(x: scr.minX + 6, y: scr.midY - 45, width: scr.width - 12, height: 90), alpha: k) }
        let s = seg(t, 0.55, 0.75) * (1 - seg(t, 1.0, 1.1))
        if s > 0 {
            let br = CGRect(x: scr.minX + 12, y: scr.maxY - 40, width: scr.width - 24, height: 24)
            var g = dd.c; g.opacity = s
            g.fill(rr(br, 12), with: .color(brandA))
            g.draw(Text("Send to Mac").font(.system(size: 9.5, weight: .bold, design: .default)).foregroundColor(.white), at: CGPoint(x: br.midX, y: br.midY))
        }
    }
    let a = CGPoint(x: phoneC.x, y: phoneC.y), ctrl = CGPoint(x: 420, y: 10)
    let u = easeInOut(seg(t, 1.0, 1.8))
    if u > 0 && u < 1 { d.trail(a, ctrl, slot, u, color: violet); let p = bez(a, ctrl, slot, u); let s = 1 - 0.5 * u; d.photoTile(CGRect(x: p.x - 45 * s, y: p.y - 40 * s, width: 90 * s, height: 80 * s)) }
    let landed = seg(t, 1.8, 2.0)
    if landed > 0 {
        let glow = 1 - seg(t, 2.0, 3.0)
        if glow > 0 { d.c.fill(circle(slot, 34), with: .radialGradient(Gradient(colors: [violet.opacity(0.6 * glow), .clear]), center: slot, startRadius: 0, endRadius: 34)) }
        d.file("photo", brandB, at: slot, size: 40 * back(landed), name: "Beach.jpg")
    }
    let toast = seg(t, 2.0, 2.2)
    if toast > 0 {
        let r = CGRect(x: win.minX + 70, y: win.maxY + 18, width: 190, height: 30)
        var g = d.c; g.opacity = toast
        g.fill(rr(r, 15), with: .color(glass(0.14)))
        g.draw(Text("Saved to Downloads, no questions").font(.system(size: 10.5, weight: .bold, design: .default)).foregroundColor(fg), at: CGPoint(x: r.midX, y: r.midY))
    }
}

func textInScene(_ d: inout D) {
    let t = d.t
    d.phone { dd, scr in
        let k = seg(t, 0.2, 0.4)
        if k > 0 {
            let r = CGRect(x: scr.minX + 8, y: scr.minY + 50, width: scr.width - 16, height: 50)
            dd.text("LocalSend", CGPoint(x: scr.midX, y: scr.maxY - 18), size: 9, weight: .bold, color: fg.opacity(0.7 * k))
            let sent = seg(t, 1.15, 1.35)
            if sent > 0 { dd.text("Sent to your Mac ✓", CGPoint(x: scr.midX, y: r.maxY + 14), size: 9, weight: .bold, color: violet.opacity(sent)) }
            var g = dd.c; g.opacity = k
            g.fill(rr(r, 10), with: .color(.white.opacity(0.92)))
            let msg = "Wi-Fi:\nblue-otter-42"  // broken before the password so it never splits at a hyphen
            let n = Int(Double(msg.count) * seg(t, 0.35, 0.9))
            // drawn in a box so the message wraps inside the bubble instead of running off its edge
            g.draw(Text(String(msg.prefix(n))).font(.system(size: 9.5, weight: .bold, design: .default)).foregroundColor(.black), in: r.insetBy(dx: 7, dy: 10))
        }
    }
    let note = CGRect(x: 30, y: 70, width: 300, height: 170)
    d.window(note, title: "Notes")
    d.text("Guests", CGPoint(x: note.minX + 20, y: note.minY + 52), size: 15, weight: .bold, anchor: .leading)
    let clip = CGPoint(x: 400, y: 120)
    // clipboard icon
    let fill = seg(t, 1.8, 2.0)
    let cb = CGRect(x: clip.x - 22, y: clip.y - 26, width: 44, height: 52)
    d.c.fill(rr(cb, 8), with: .color(fill > 0 ? brandA.opacity(0.4 + 0.5 * fill) : glass(0.12)))
    d.c.stroke(rr(cb, 8), with: .color(fg.opacity(0.5)), lineWidth: 1.5)
    d.c.fill(rr(CGRect(x: clip.x - 10, y: cb.minY - 5, width: 20, height: 9), 3), with: .color(fg.opacity(0.7)))
    for j in 0..<3 { d.c.fill(Path(CGRect(x: cb.minX + 9, y: cb.minY + 16 + CGFloat(j) * 9, width: 26 - CGFloat(j) * 5, height: 3)), with: .color(Color.white.opacity(0.85 * fill))) }
    d.caption("Clipboard", CGPoint(x: clip.x, y: cb.maxY + 14), size: 10, weight: .bold, alpha: 0.7)
    let a = CGPoint(x: phoneC.x, y: phoneC.y - 30), ctrl = CGPoint(x: 480, y: 20)
    let u = easeInOut(seg(t, 1.15, 1.8))
    if u > 0 && u < 1 {
        d.trail(a, ctrl, clip, u, color: violet)
        let p = bez(a, ctrl, clip, u)
        d.c.fill(rr(CGRect(x: p.x - 36, y: p.y - 11, width: 72, height: 22), 11), with: .color(hex(0x7B2D5B)))
        d.text("“Wi-Fi…”", p, size: 10, weight: .bold, color: .white)
    }
    d.keys(["⌘", "V"], at: CGPoint(x: 180, y: 300), from: 2.1, press: seg(t, 2.35, 2.65))
    let pasted = seg(t, 2.6, 2.75)
    if pasted > 0 { d.text("Wi-Fi: blue-otter-42", CGPoint(x: note.minX + 20, y: note.minY + 82), size: 13, weight: .medium, color: fg.opacity(pasted), anchor: .leading, rounded: false) }
    if t > 2.6 && t < 3.2 { d.c.fill(Path(CGRect(x: note.minX + 20, y: note.minY + 94, width: 150 * pasted, height: 2)), with: .color(violet.opacity(1 - seg(t, 2.9, 3.2)))) }
}

func strangerScene(_ d: inout D) {
    let t = d.t
    d.phone(island: true) { dd, scr in
        dd.text("Sam's iPhone", CGPoint(x: scr.midX, y: scr.maxY - 18), size: 9, weight: .bold, color: fg.opacity(0.8))
        let k = seg(t, 0.2, 0.4) * (1 - seg(t, 0.9, 1.0))
        if k > 0 { dd.photoTile(CGRect(x: scr.minX + 6, y: scr.midY - 45, width: scr.width - 12, height: 90), alpha: k) }
    }
    d.caption("Not one of your devices", CGPoint(x: phoneC.x, y: phoneC.y + 128), size: 10, weight: .bold, alpha: seg(t, 0.2, 0.5), color: amber)
    // flies, then stops and waits
    let a = CGPoint(x: phoneC.x, y: phoneC.y), stop = CGPoint(x: 370, y: 90), land = CGPoint(x: 150, y: 250)
    let u1 = easeOut(seg(t, 0.9, 1.4))
    let held = t > 1.4 && t < 2.35
    let u2 = easeInOut(seg(t, 2.35, 2.9))
    if u1 > 0 && u2 < 1 {
        let p = u2 > 0 ? lerp(stop, land, u2) : lerp(a, stop, u1)
        let s: CGFloat = held ? 0.55 + 0.03 * CGFloat(sin(t * 12)) : 0.55
        if u1 < 1 { d.trail(a, lerp(a, stop, 0.5), stop, u1, color: amber) }
        d.photoTile(CGRect(x: p.x - 45 * s, y: p.y - 40 * s, width: 90 * s, height: 80 * s))
    }
    // the prompt
    let pk = seg(t, 1.35, 1.6) * (1 - seg(t, 2.3, 2.5))
    if pk > 0 {
        let r = CGRect(x: 60, y: 130, width: 250, height: 110)
        var g = d.c; g.opacity = pk
        g.addFilter(.shadow(color: shade(0.5), radius: 14, y: 6))
        g.fill(rr(r, 14), with: .color(sheet))
        var h = d.c; h.opacity = pk
        h.stroke(rr(r, 14), with: .color(fg.opacity(DARK ? 0.25 : 0.1)), lineWidth: 1)
        h.draw(Text("Sam's iPhone wants to send").font(.system(size: 12.5, weight: .bold, design: .default)).foregroundColor(fg), at: CGPoint(x: r.midX, y: r.minY + 24))
        h.draw(Text("1 photo · Beach.jpg").font(.system(size: 10.5, weight: .medium, design: .default)).foregroundColor(fg.opacity(0.7)), at: CGPoint(x: r.midX, y: r.minY + 44))
        let dec = CGRect(x: r.minX + 16, y: r.maxY - 42, width: 100, height: 28), acc = CGRect(x: r.maxX - 116, y: r.maxY - 42, width: 100, height: 28)
        h.fill(rr(dec, 14), with: .color(fg.opacity(0.1)))
        h.draw(Text("Decline").font(.system(size: 11, weight: .bold, design: .default)).foregroundColor(fg), at: CGPoint(x: dec.midX, y: dec.midY))
        h.fill(rr(acc, 14), with: .linearGradient(Gradient(colors: [brandA, brandB]), startPoint: CGPoint(x: acc.minX, y: 0), endPoint: CGPoint(x: acc.maxX, y: 0)))
        h.draw(Text("Accept").font(.system(size: 11, weight: .bold, design: .default)).foregroundColor(.white), at: CGPoint(x: acc.midX, y: acc.midY))
        let cur = lerp(CGPoint(x: 200, y: 320), CGPoint(x: acc.midX + 4, y: acc.midY + 2), easeInOut(seg(t, 1.6, 2.05)))
        var dd = d; dd.c.opacity = pk
        dd.cursor(at: cur, click: seg(t, 2.05, 2.3))
    }
    let landed = seg(t, 2.9, 3.05)
    if landed > 0 { d.file("photo", brandB, at: land, size: 40 * back(landed), name: "Beach.jpg") }
    d.caption("You decide who gets in", CGPoint(x: 185, y: 330), size: 12, weight: .bold, alpha: 0.7 * seg(t, 2.9, 3.2))
}

func receivedScene(_ d: inout D) {
    let t = d.t
    d.menuBarQ(at: qAt, glow: seg(t, 0.2, 0.4) * (1 - seg(t, 0.6, 0.9)))
    let panelR = CGRect(x: 250, y: 30, width: 230, height: 190)
    let pk = seg(t, 0.35, 0.6)
    d.panel(panelR, k: pk)
    if pk > 0 { var g = d.c; g.opacity = pk; g.draw(Text("From your phone").font(.system(size: 10, weight: .bold, design: .default)).foregroundColor(violet), at: CGPoint(x: panelR.minX + 12, y: panelR.minY + 55), anchor: .leading) }
    let items = [("Beach.jpg", "Pixel 8 Pro · just now"), ("Wi-Fi password", "Copied · 2 min ago"), ("Receipt.pdf", "Pixel 8 Pro · 1 h ago")]
    for (i, it) in items.enumerated() {
        let r = CGRect(x: panelR.minX + 8, y: panelR.minY + 66 + CGFloat(i) * 36, width: panelR.width - 16, height: 32)
        let ak = seg(t, 0.7 + Double(i) * 0.18, 0.9 + Double(i) * 0.18)
        var dd = d; dd.c.opacity = pk
        dd.row(r.offsetBy(dx: 10 * (1 - ak), dy: 0), icon: "↓", color: violet, title: it.0, sub: it.1, alpha: ak, trailing: "↗", highlight: i == 0 ? seg(t, 1.7, 1.9) : 0)
    }
    let target = CGPoint(x: panelR.maxX - 22, y: panelR.minY + 82)
    let cur = lerp(CGPoint(x: 120, y: 300), target, easeInOut(seg(t, 1.2, 1.8)))
    let finder = seg(t, 2.2, 2.45)
    if finder > 0 {
        let win = CGRect(x: 16, y: 150, width: 218, height: 150)
        var dd = d; dd.c.opacity = finder
        dd.window(win, title: "Downloads")
        dd.file("photo", brandB, at: CGPoint(x: win.minX + 60, y: win.minY + 72), name: "Beach.jpg", selected: 1)
        dd.file("doc", orange, at: CGPoint(x: win.minX + 160, y: win.minY + 72), name: "Receipt.pdf")
    }
    d.cursor(at: cur, click: seg(t, 1.9, 2.15))
}

// MARK: - Render

struct Frame: View {
    let t: Double
    let scene: Scene
    var body: some View {
        Canvas { c, _ in
            var d = D(c: c, t: t)
            if !TRANSPARENT { d.background() }
            var s = D(c: c, t: t)
            scene(&s)
        } symbols: {
            ForEach(["photo": "photo.fill", "doc": "doc.fill", "text": "doc.text.fill", "music": "music.note", "search": "magnifyingglass"].sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                Image(systemName: v).font(.system(size: 18, weight: .bold)).foregroundStyle(.white).tag(k)
            }
        }
        .frame(width: W, height: H)
    }
}

@main struct Main {
    @MainActor static func main() {
        let scenes: [(String, Scene)] = [("1-finder", finderScene), ("2-clipboard", clipboardScene), ("3-browser", browserScene), ("4-share", shareScene),
                                         ("6-waiting", waitingScene), ("7-send-again", sendAgainScene), ("8-smaller", smallerScene), ("9-zip", zipScene), ("10-devices", multiDeviceScene),
                                         ("11-saves", savesScene), ("12-text", textInScene), ("13-strangers", strangerScene), ("14-received", receivedScene)]
        let only = CommandLine.arguments.dropFirst().first
        for (name, scene) in scenes where only == nil || name.hasPrefix(only!) {
            let dir = (TRANSPARENT ? "frames-alpha" : "frames") + (DARK ? "-dark/" : "/") + name
            try? FileManager.default.removeItem(atPath: dir)
            try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for i in 0..<Int(VIDEO_LEN * FPS) {
                let r = ImageRenderer(content: Frame(t: sceneTime(Double(i) / FPS), scene: scene))
                r.scale = 2
                let rep = NSBitmapImageRep(data: r.nsImage!.tiffRepresentation!)!
                try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: String(format: "%@/%03d.png", dir, i)))
            }
            print(name, "done")
        }
    }
}
