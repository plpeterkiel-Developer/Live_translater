import Foundation
import ScreenCaptureKit

/// Looks up on-screen windows so the user can pick the browser window that's
/// showing the documentary during calibration.
enum WindowPicker {
    /// Returns candidate windows, preferring known browsers but including
    /// everything on-screen so the user can pick any window if needed.
    static func listCandidateWindows() async throws -> [SCWindow] {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )

        let browserBundleIDs: Set<String> = [
            "com.apple.Safari",
            "com.google.Chrome",
            "com.brave.Browser",
            "org.mozilla.firefox",
            "com.microsoft.edgemac"
        ]

        let windows = content.windows.filter { window in
            // Require a reasonably sized on-screen window with a title;
            // filters out menu bar items, invisible helper windows, etc.
            guard let frame = window.frame as CGRect?, frame.width > 200, frame.height > 200 else {
                return false
            }
            return true
        }

        return windows.sorted { lhs, rhs in
            let lhsIsBrowser = browserBundleIDs.contains(lhs.owningApplication?.bundleIdentifier ?? "")
            let rhsIsBrowser = browserBundleIDs.contains(rhs.owningApplication?.bundleIdentifier ?? "")
            if lhsIsBrowser != rhsIsBrowser {
                return lhsIsBrowser
            }
            return (lhs.title ?? "") < (rhs.title ?? "")
        }
    }

    /// Re-fetches the current frame/state of a previously chosen window, by
    /// matching on windowID. Returns nil if the window has closed.
    static func refresh(windowID: CGWindowID) async throws -> SCWindow? {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        return content.windows.first { $0.windowID == windowID }
    }
}
