import AppKit
import SwiftUI

/// Borderless, transparent, always-on-top window that the user drags/resizes
/// over the subtitle area of their browser window during calibration. The
/// video keeps playing underneath since this window has no opaque content.
final class CalibrationOverlayWindow: NSWindow {
    private var hostingView: NSHostingView<CalibrationView>?

    convenience init(initialScreenRect: CGRect) {
        self.init(
            contentRect: initialScreenRect,
            styleMask: [.borderless, .resizable],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        ignoresMouseEvents = false
    }

    func attach(model: CalibrationModel) {
        let view = CalibrationView(model: model)
        let hosting = NSHostingView(rootView: view)
        self.hostingView = hosting
        self.contentView = hosting
    }
}
