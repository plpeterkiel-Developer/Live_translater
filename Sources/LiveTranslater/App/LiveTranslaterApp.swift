import AppKit

/// Menu-bar-only app entry point. Sets the activation policy to `.accessory`
/// so the app has no Dock icon, equivalent to `LSUIElement` without needing
/// an Xcode-managed Info.plist for this SwiftPM executable.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private let pipeline = PipelineController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        statusItemController = StatusItemController(pipeline: pipeline)
        checkScreenRecordingPermission()
    }

    private func checkScreenRecordingPermission() {
        if !CGPreflightScreenCaptureAccess() {
            _ = CGRequestScreenCaptureAccess()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
