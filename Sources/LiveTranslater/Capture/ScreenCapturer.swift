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

enum ScreenCapturerError: Error, LocalizedError {
    case windowNotFound
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .windowNotFound:
            return "The calibrated window could not be found (it may have been closed or minimized)."
        case .captureFailed(let message):
            return "Capture failed: \(message)"
        }
    }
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

    /// Captures the calibrated rectangle. Crops in software after capturing
    /// the full window rather than using SCStreamConfiguration.sourceRect —
    /// empirically, sourceRect combined with a small output width/height
    /// produced a solid-black result even though the same rect correctly
    /// selects the subtitle text when applied to a full-window capture
    /// (verified directly against saved capture output during diagnosis).
    /// Likely cause: sourceRect being applied after downscaling to the tiny
    /// output size rather than before, landing out of bounds.
    func captureCroppedImage() async throws -> CGImage {
        let window = try await resolveWindow()

        let filter = SCContentFilter(desktopIndependentWindow: window)

        let config = SCStreamConfiguration()
        config.showsCursor = false
        config.width = max(1, Int(window.frame.width))
        config.height = max(1, Int(window.frame.height))
        config.captureResolution = .best

        let fullImage: CGImage
        do {
            fullImage = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: config
            )
        } catch {
            // A window that's been minimized/covered can transiently fail;
            // let the caller's per-tick error handling decide whether to
            // retry or prompt for recalibration.
            throw ScreenCapturerError.captureFailed(error.localizedDescription)
        }

        guard let cropped = fullImage.cropping(to: target.localRect) else {
            throw ScreenCapturerError.captureFailed("Failed to crop captured image to the calibrated rect")
        }
        return cropped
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
