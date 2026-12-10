import SwiftUI
import AppKit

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
