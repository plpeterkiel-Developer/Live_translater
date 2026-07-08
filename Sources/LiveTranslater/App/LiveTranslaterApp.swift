import AppKit

/// Menu-bar-only app entry point. Sets the activation policy to `.accessory`
/// so the app has no Dock icon, equivalent to `LSUIElement` without needing
/// an Xcode-managed Info.plist for this SwiftPM executable.
@MainActor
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

    // This is a menu-bar-only app: the calibration overlay is the only
    // NSWindow it ever creates, and closing it (Finish Calibration) must not
    // be treated as "the app's last window closed, so quit."
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct LiveTranslaterMain {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}
