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
