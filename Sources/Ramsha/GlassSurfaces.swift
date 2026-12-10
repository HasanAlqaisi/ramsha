import SwiftUI
import AppKit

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

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = MarkerView()
        let coordinator = context.coordinator
        view.onLayout = { [weak view] in
            guard let view else { return }
            coordinator.scheduleSync(from: view)
        }
        DispatchQueue.main.async { apply(from: view, coordinator: coordinator) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        let coordinator = context.coordinator
        DispatchQueue.main.async { apply(from: view, coordinator: coordinator) }
    }

    private func apply(from marker: NSView, coordinator: Coordinator) {
        guard let window = marker.window, let content = window.contentView else { return }
        coordinator.attach(to: window)
        coordinator.syncSize(from: marker)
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

    private final class MarkerView: NSView {
        var onLayout: (() -> Void)?
        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            onLayout?()
        }
        override func layout() {
            super.layout()
            onLayout?()
        }
    }

    /// Keeps the MenuBarExtra window tightly sized to its SwiftUI content and pinned to the top edge
    /// under the menu bar when sections appear or disappear (e.g. clearing Activity or Waiting list).
    final class Coordinator {
        private weak var window: NSWindow?
        private var observers: [NSObjectProtocol] = []
        private var anchoredMaxY: CGFloat?
        private var anchoredScreenID: ObjectIdentifier?
        private var syncScheduled = false

        func attach(to window: NSWindow) {
            if self.window === window {
                if anchoredMaxY == nil, window.isVisible { captureAnchor(for: window) }
                return
            }
            detach()
            self.window = window
            if window.isVisible { captureAnchor(for: window) }
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self, weak window] _ in
                guard let self, let window else { return }
                self.captureAnchor(for: window)
            })
            observers.append(center.addObserver(forName: NSWindow.didResizeNotification, object: window, queue: .main) { [weak self, weak window] _ in
                guard let self, let window else { return }
                self.pinTopEdge(of: window)
            })
            observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
                self?.anchoredMaxY = nil
                self?.anchoredScreenID = nil
            })
            observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self] _ in
                self?.anchoredMaxY = nil
                self?.anchoredScreenID = nil
            })
        }

        func scheduleSync(from marker: NSView) {
            guard !syncScheduled else { return }
            syncScheduled = true
            DispatchQueue.main.async { [weak self, weak marker] in
                guard let self else { return }
                self.syncScheduled = false
                guard let marker else { return }
                self.syncSize(from: marker)
            }
        }

        func syncSize(from marker: NSView) {
            guard let window = marker.window, window.isVisible else { return }
            attach(to: window)
            let contentHeight = ceil(marker.bounds.height)
            guard contentHeight > 20 else { return }
            let frame = window.frame
            let targetHeight = window.frameRect(
                forContentRect: NSRect(x: 0, y: 0, width: window.contentLayoutRect.width, height: contentHeight)
            ).height
            let targetMaxY = anchoredMaxY ?? frame.maxY
            if abs(frame.height - targetHeight) > 1 || abs(frame.maxY - targetMaxY) > 0.5 {
                let newFrame = NSRect(x: frame.origin.x, y: targetMaxY - targetHeight,
                                      width: frame.width, height: targetHeight)
                window.setFrame(newFrame, display: true)
            }
        }

        private func captureAnchor(for window: NSWindow) {
            guard window.isVisible, let screen = window.screen else { return }
            anchoredMaxY = window.frame.maxY
            anchoredScreenID = ObjectIdentifier(screen)
        }

        private func pinTopEdge(of window: NSWindow) {
            guard window.isVisible, let screen = window.screen else { return }
            let screenID = ObjectIdentifier(screen)
            guard let targetMaxY = anchoredMaxY, anchoredScreenID == screenID else {
                captureAnchor(for: window)
                return
            }
            let frame = window.frame
            if abs(frame.maxY - targetMaxY) > 0.5 {
                window.setFrameOrigin(NSPoint(x: frame.origin.x, y: targetMaxY - frame.height))
            }
        }

        private func detach() {
            let center = NotificationCenter.default
            for observer in observers { center.removeObserver(observer) }
            observers.removeAll()
            window = nil
        }

        deinit { detach() }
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
