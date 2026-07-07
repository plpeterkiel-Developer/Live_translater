import Foundation
import ScreenCaptureKit
import CoreGraphics
import CoreImage

/// A calibrated capture target: a specific window plus a rectangle within
/// that window's local coordinate space (the subtitle area).
struct CaptureTarget: Sendable {
    var windowID: CGWindowID
    /// Rectangle in the window's own local coordinate space (origin top-left,
    /// points not pixels), as produced by the calibration overlay.
    var localRect: CGRect
}

enum ScreenCapturerError: Error {
    case windowNotFound
    case captureFailed(String)
}

/// Periodically captures a cropped still image of the calibrated subtitle
/// region from a specific window, using ScreenCaptureKit's one-shot
/// screenshot API rather than a continuous stream (see plan Section 1: a
/// still-image poll every ~300ms is simpler and sufficient since subtitles
/// don't change faster than about once a second).
actor ScreenCapturer {
    private var target: CaptureTarget
    private var cachedWindow: SCWindow?

    init(target: CaptureTarget) {
        self.target = target
    }

    func updateTarget(_ target: CaptureTarget) {
        self.target = target
        self.cachedWindow = nil
    }

    /// Captures the calibrated rectangle, cropped at source so only the
    /// small subtitle region is ever rendered, never the full window/screen.
    func captureCroppedImage() async throws -> CGImage {
        let window = try await resolveWindow()

        let filter = SCContentFilter(desktopIndependentWindow: window)

        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.sourceRect = target.localRect
        // Scale the output to the rect's own point size (x1). Vision doesn't
        // need Retina-scale input for short subtitle lines, and keeping the
        // output small keeps every tick cheap.
        config.width = max(1, Int(target.localRect.width))
        config.height = max(1, Int(target.localRect.height))
        config.captureResolution = .best

        do {
            return try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            // A window that's been minimized/covered can transiently fail;
            // let the caller's per-tick error handling decide whether to
            // retry or prompt for recalibration.
            throw ScreenCapturerError.captureFailed(error.localizedDescription)
        }
    }

    private func resolveWindow() async throws -> SCWindow {
        if let cachedWindow {
            return cachedWindow
        }
        guard let window = try await WindowPicker.refresh(windowID: target.windowID) else {
            throw ScreenCapturerError.windowNotFound
        }
        cachedWindow = window
        return window
    }
}
