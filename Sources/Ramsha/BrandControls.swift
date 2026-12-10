import SwiftUI
import AppKit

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
