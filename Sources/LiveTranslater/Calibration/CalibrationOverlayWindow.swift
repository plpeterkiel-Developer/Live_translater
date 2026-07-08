import AppKit
import SwiftUI
import Combine

/// Borderless, transparent, always-on-top window that the user drags/resizes
/// over the subtitle area of their browser window during calibration. The
/// video keeps playing underneath since this window has no opaque content.
final class CalibrationOverlayWindow: NSWindow {
    private var hostingView: NSHostingView<CalibrationView>?
    private var cancellables = Set<AnyCancellable>()
    private weak var model: CalibrationModel?
    private var targetWindowFrame: CGRect = .zero
    // Guards against feedback loops between the model->window sink below and
    // the window->model observers added in attach(model:): a change we just
    // applied from one side shouldn't immediately bounce back to the other.
    private var isApplyingModelChange = false

    convenience init(initialScreenRect: CGRect) {
        self.init(
            contentRect: Self.appKitRect(fromQuartzRect: initialScreenRect),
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

        // Defaults to true, which makes -close send this window an *extra*
        // release on top of ARC's — a double-release once our own strong
        // property (StatusItemController.calibrationWindow) is niled too.
        isReleasedWhenClosed = false
    }

    // Borderless windows return NO from canBecomeKeyWindow by default, which
    // breaks the drag gesture's ability to keep tracking mouse events.
    override var canBecomeKey: Bool { true }

    func attach(model: CalibrationModel, targetWindowFrame: CGRect) {
        self.model = model
        self.targetWindowFrame = targetWindowFrame

        let view = CalibrationView(model: model)
        let hosting = NSHostingView(rootView: view)
        self.hostingView = hosting
        self.contentView = hosting

        // model.frame lives in Quartz/CG space (origin top-left, y-down —
        // same convention as SCWindow.frame, CaptureTarget.localRect, and
        // SwiftUI's DragGesture.translation). NSWindow.setFrame expects
        // AppKit screen space (origin bottom-left, y-up), so convert here,
        // at the boundary, rather than anywhere upstream.
        model.$frame
            .sink { [weak self] quartzRect in
                guard let self, !self.isApplyingModelChange else { return }
                let appKitRect = Self.appKitRect(fromQuartzRect: quartzRect)
                guard self.frame != appKitRect else { return }
                // Prevents the didResize/didMove notification this setFrame
                // is about to post (synchronously) from re-entering
                // windowFrameDidChange — a Quartz->AppKit->Quartz round trip
                // isn't guaranteed bit-identical, so the equality guard
                // there can't be relied on alone to stop the re-entry.
                self.isApplyingModelChange = true
                self.setFrame(appKitRect, display: true)
                self.isApplyingModelChange = false
            }
            .store(in: &cancellables)

        // The window's own .resizable style mask lets AppKit resize this
        // window directly via an edge drag, bypassing CalibrationView's
        // SwiftUI DragGesture (and thus model.frame) entirely. Without this,
        // model.frame goes stale the moment the user resizes rather than
        // just moves the overlay, and everything downstream (the final
        // calibrated capture rect, the live OCR preview) keeps using the
        // pre-resize geometry.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowFrameDidChange),
            name: NSWindow.didResizeNotification,
            object: self
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowFrameDidChange),
            name: NSWindow.didMoveNotification,
            object: self
        )
        // didResize/didMove fire continuously during an interactive drag —
        // restarting the whole async preview-capture task on every one of
        // those intermediate steps piles up ScreenCaptureKit XPC work faster
        // than it can drain, which is what made Finish Calibration hang.
        // Only restart the preview once, when the live resize actually ends.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowDidEndLiveResize),
            name: NSWindow.didEndLiveResizeNotification,
            object: self
        )
    }

    /// NotificationCenter.addObserver retains its observer strongly, so
    /// without this, every calibration session would leak this window
    /// forever (it'd never deinit, since a new one is created each time
    /// Calibrate… runs). Call before dropping the last strong reference.
    func detachFrameObservers() {
        NotificationCenter.default.removeObserver(self, name: NSWindow.didResizeNotification, object: self)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didMoveNotification, object: self)
        NotificationCenter.default.removeObserver(self, name: NSWindow.didEndLiveResizeNotification, object: self)
    }

    @objc private func windowFrameDidChange() {
        guard let model, !isApplyingModelChange else { return }
        let quartzRect = Self.quartzRect(fromAppKitRect: frame)
        guard model.frame != quartzRect else { return }
        // Symmetric with the model->window sink's own guard: prevents this
        // write from bouncing back through model.$frame's sink, which could
        // otherwise re-setFrame with a floating-point-perturbed rect (Quartz
        // ->AppKit->Quartz isn't guaranteed bit-identical) and, since this
        // fires continuously during a live resize, compound into visible
        // position drift by the time the drag ends.
        isApplyingModelChange = true
        model.frame = quartzRect
        model.commitDrag()
        isApplyingModelChange = false
    }

    @objc private func windowDidEndLiveResize() {
        guard let model else { return }
        let quartzRect = Self.quartzRect(fromAppKitRect: frame)
        let localRect = CGRect(
            x: quartzRect.minX - targetWindowFrame.minX,
            y: quartzRect.minY - targetWindowFrame.minY,
            width: quartzRect.width,
            height: quartzRect.height
        )
        model.updatePreviewRect(localRect)
    }

    /// Converts a rect in Quartz/CG display coordinates (origin top-left, y
    /// increasing downward) into AppKit screen coordinates (origin
    /// bottom-left, y increasing upward).
    ///
    /// Single/primary-display only — this app has no multi-monitor support
    /// (see README, "What's intentionally not built"). `NSScreen.screens[0]`
    /// is guaranteed by AppKit to be the screen containing the menu bar,
    /// whose AppKit origin (0, 0) coincides with the Quartz global origin,
    /// so its height is the only reference needed to flip the y-axis.
    private static func appKitRect(fromQuartzRect rect: CGRect) -> CGRect {
        guard let primaryScreenHeight = NSScreen.screens.first?.frame.height else {
            return rect
        }
        return CGRect(
            x: rect.minX,
            y: primaryScreenHeight - rect.minY - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    /// The reverse of `appKitRect(fromQuartzRect:)` — same single-display
    /// caveat applies. The conversion is its own inverse (flipping twice
    /// around the same axis returns the original value), so this shares the
    /// identical formula.
    private static func quartzRect(fromAppKitRect rect: CGRect) -> CGRect {
        appKitRect(fromQuartzRect: rect)
    }
}
