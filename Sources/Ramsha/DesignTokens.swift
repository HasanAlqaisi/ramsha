// Ramsha design tokens, from the Echo identity canvas (the design hand-off). See DESIGN.md.
// Light and dark follow the Mac's appearance automatically.

import SwiftUI
import AppKit

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
    static func ramsha(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }
}

extension Color {
    enum Ramsha {
        /// Tint over the Liquid Glass material for windows, the panel, the bubble and pop-ups.
        static let glassTint = Color(nsColor: .ramsha(light: NSColor(hex: 0xFFF7F2, alpha: 0.86), dark: NSColor(hex: 0x22151B, alpha: 0.88)))
        /// Hairline border on glass, buttons and key caps.
        static let edge = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1822, alpha: 0.14), dark: NSColor(hex: 0xFFFFFF, alpha: 0.12)))
        /// Grouped rows, cards, the drop area hover.
        static let fill = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1822, alpha: 0.06), dark: NSColor(hex: 0xFFEFE6, alpha: 0.07)))
        /// Secondary buttons, icon circles, progress track.
        static let fillStrong = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1822, alpha: 0.1), dark: NSColor(hex: 0xFFEFE6, alpha: 0.12)))
        /// Lines between rows.
        static let separator = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1822, alpha: 0.1), dark: NSColor(hex: 0xFFEFE6, alpha: 0.1)))
        /// Primary text.
        static let text = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1822), dark: NSColor(hex: 0xFFEFE6)))
        /// Subtitles, captions, shortcuts in menus.
        static let textSecondary = Color(nsColor: .ramsha(light: NSColor(hex: 0x6B5159), dark: NSColor(hex: 0xC8AEB5)))
        /// Disabled text only.
        static let textTertiary = Color(nsColor: .ramsha(light: NSColor(hex: 0x806670), dark: NSColor(hex: 0xB49AA3)))
        /// ACTIONS AND THE MOMENT OF SENDING ONLY: main buttons, send progress, the echo while sending.
        static let coral = Color(nsColor: .ramsha(light: NSColor(hex: 0xE9643F), dark: NSColor(hex: 0xFF8760)))
        /// Text and icons on coral.
        static let onCoral = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1208), dark: NSColor(hex: 0x2B1208)))
        /// Coral as small text, e.g. "Get it free".
        static let coralText = Color(nsColor: .ramsha(light: NSColor(hex: 0xB8361F), dark: NSColor(hex: 0xFF8760)))
        /// Structure and anything arriving: toggles, badges, Accept, receive progress.
        static let plum = Color(nsColor: .ramsha(light: NSColor(hex: 0x7B2D5B), dark: NSColor(hex: 0xF0A9CF)))
        /// Plum as text or icon.
        static let plumText = Color(nsColor: .ramsha(light: NSColor(hex: 0x7B2D5B), dark: NSColor(hex: 0xF0A9CF)))
        /// Status: sent / ready. Filled dot.
        static let sent = Color(nsColor: .ramsha(light: NSColor(hex: 0x1E8A5C), dark: NSColor(hex: 0x5AD39B)))
        /// Status: waiting, phone away. A pause, not a problem. Ring.
        static let waiting = Color(nsColor: .ramsha(light: NSColor(hex: 0x7383D6), dark: NSColor(hex: 0x8A93E8)))
        /// Status: failed only. Diamond.
        static let failed = Color(nsColor: .ramsha(light: NSColor(hex: 0xB01E34), dark: NSColor(hex: 0xE8485F)))
        /// The phone card in the menu bar panel.
        static let inkCard = Color(nsColor: .ramsha(light: NSColor(hex: 0x2B1822), dark: NSColor(hex: 0x3A2430)))
        /// Text on the ink card.
        static let onInk = Color(nsColor: .ramsha(light: NSColor(hex: 0xFFEFE6), dark: NSColor(hex: 0xFFEFE6)))
        /// Secondary text on the ink card.
        static let onInkSecondary = Color(nsColor: .ramsha(light: NSColor(hex: 0xD9C2C9), dark: NSColor(hex: 0xD9C2C9)))
        /// Buttons and circles on the ink card.
        static let inkFill = Color(nsColor: .ramsha(light: NSColor(hex: 0xFFEFE6, alpha: 0.12), dark: NSColor(hex: 0xFFEFE6, alpha: 0.12)))
    }
}

enum RamshaMetrics {
    // Sizes in points
    static let menuBarPanelWidth: CGFloat = 290
    static let mainWindowWidth: CGFloat = 380
    static let sendBubbleWidth: CGFloat = 312
    static let receivePopUpWidth: CGFloat = 320
    static let pairingSheetWidth: CGFloat = 340
    static let shortcutsSheetWidth: CGFloat = 380
    static let addDeviceSheetWidth: CGFloat = 360
    static let settingsSize = CGSize(width: 440, height: 600)
    static let tourSize = CGSize(width: 720, height: 632)
    static let reportSize = CGSize(width: 480, height: 584)
    // Corner radii
    static let windowRadius: CGFloat = 26
    static let panelRadius: CGFloat = 18
    static let popUpRadius: CGFloat = 20
    static let bubbleRadius: CGFloat = 26   // capsule, 52 tall
    static let cardRadius: CGFloat = 14     // ink card, grouped rows, file row
    static let rowRadius: CGFloat = 8       // menu rows
    static let dropAreaRadius: CGFloat = 18
    // Controls (all buttons are capsules)
    static let buttonSmall: CGFloat = 28
    static let buttonRegular: CGFloat = 32
    static let buttonLarge: CGFloat = 44   // "Send to Pixel 8 Pro" in the main window
    static let menuRowHeight: CGFloat = 30
    static let activityRowHeight: CGFloat = 44
    static let statusDot: CGFloat = 8
    static let progressHeight: CGFloat = 6
    static let minimumTextSize: CGFloat = 11
}
