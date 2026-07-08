import AppKit
import ScreenCaptureKit
import Combine

/// Owns the menu-bar status item: Calibrate..., Start/Stop, a last-read
/// line indicator, and Quit. This is the app's only always-visible UI.
@MainActor
final class StatusItemController {
    private let statusItem: NSStatusItem
    private let pipeline: PipelineController
    private var calibrationWindow: CalibrationOverlayWindow?
    private var calibrationModel: CalibrationModel?
    private var pendingWindow: SCWindow?
    private var cancellables = Set<AnyCancellable>()

    private let calibrateItem = NSMenuItem(title: "Calibrate…", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "Start", action: nil, keyEquivalent: "")
    private let lastLineItem = NSMenuItem(title: "Last line: (none)", action: nil, keyEquivalent: "")

    private var calibratedTarget: CaptureTarget?
    // Window-local, matching what CalibrationStore actually persists (see
    // finishCalibration, which saves toLocalRect(...), not a screen rect).
    private var savedLocalCalibrationRect: CGRect?

    init(pipeline: PipelineController) {
        self.pipeline = pipeline
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "captions.bubble", accessibilityDescription: "LiveTranslater")
        }

        let menu = NSMenu()
        calibrateItem.target = self
        calibrateItem.action = #selector(startCalibration)
        menu.addItem(calibrateItem)

        toggleItem.target = self
        toggleItem.action = #selector(toggleRunning)
        toggleItem.isEnabled = false
        menu.addItem(toggleItem)

        menu.addItem(.separator())
        lastLineItem.isEnabled = false
        menu.addItem(lastLineItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        statusItem.menu = menu

        pipeline.$lastSpokenLine
            .receive(on: DispatchQueue.main)
            .sink { [weak self] line in
                self?.lastLineItem.title = "Last line: \(line.isEmpty ? "(none)" : line)"
            }
            .store(in: &cancellables)

        pipeline.$runState
            .receive(on: DispatchQueue.main)
            .sink { [weak self] state in
                self?.updateToggleTitle(for: state)
            }
            .store(in: &cancellables)

        // Pre-fill calibration with the last-used rectangle; user still
        // confirms via live preview before Start becomes usable, so no
        // validation against the current target window is needed here.
        savedLocalCalibrationRect = CalibrationStore.loadRect()
    }

    private func updateToggleTitle(for state: PipelineController.RunState) {
        switch state {
        case .idle:
            toggleItem.title = "Start"
        case .running:
            toggleItem.title = "Stop"
        case .stalled(let reason):
            toggleItem.title = "Stop (stalled: \(reason))"
        }
    }

    @objc private func startCalibration() {
        Task {
            do {
                let windows = try await WindowPicker.listCandidateWindows()
                guard let window = self.chooseWindow(from: windows) else { return }
                self.pendingWindow = window

                let screenRect: CGRect
                if let savedLocalRect = self.savedLocalCalibrationRect {
                    // Saved as window-local (see finishCalibration), so
                    // reconstruct the screen rect against *this* window's
                    // current frame — correct even if the window has moved
                    // since the last calibration.
                    screenRect = CGRect(
                        x: window.frame.minX + savedLocalRect.minX,
                        y: window.frame.minY + savedLocalRect.minY,
                        width: savedLocalRect.width,
                        height: savedLocalRect.height
                    )
                } else {
                    screenRect = CGRect(
                        x: window.frame.minX + window.frame.width * 0.15,
                        y: window.frame.minY + window.frame.height * 0.75,
                        width: window.frame.width * 0.7,
                        height: window.frame.height * 0.15
                    )
                }

                let model = CalibrationModel(initialFrame: screenRect)
                self.calibrationModel = model

                let overlay = CalibrationOverlayWindow(initialScreenRect: screenRect)
                overlay.attach(model: model, targetWindowFrame: window.frame)
                overlay.makeKeyAndOrderFront(nil)
                self.calibrationWindow = overlay

                let localRect = self.toLocalRect(screenRect, windowFrame: window.frame)
                model.startPreview(windowID: window.windowID, localRect: localRect)

                self.calibrateItem.title = "Finish Calibration"
                self.calibrateItem.action = #selector(self.finishCalibration)
            } catch {
                NSLog("Calibration failed to list windows: \(error)")
            }
        }
    }

    /// With more than one candidate, `windows.first` can silently pick the
    /// wrong browser window/tab (see README "Known risks," item 4) — let the
    /// user disambiguate instead of guessing.
    private func chooseWindow(from windows: [SCWindow]) -> SCWindow? {
        guard windows.count > 1 else { return windows.first }

        let alert = NSAlert()
        alert.messageText = "Choose the window to calibrate"
        alert.informativeText = "Multiple windows were found. Select the one showing the Danish subtitles."

        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        for window in windows {
            let appName = window.owningApplication?.applicationName ?? window.owningApplication?.bundleIdentifier ?? "Unknown"
            let title = (window.title?.isEmpty == false) ? window.title! : "(untitled)"
            popup.addItem(withTitle: "\(appName) — \(title)")
        }
        alert.accessoryView = popup

        alert.addButton(withTitle: "Calibrate")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return windows[popup.indexOfSelectedItem]
    }

    @objc private func finishCalibration() {
        guard let window = pendingWindow, let model = calibrationModel else { return }
        let localRect = toLocalRect(model.frame, windowFrame: window.frame)

        calibratedTarget = CaptureTarget(windowID: window.windowID, localRect: localRect)
        savedLocalCalibrationRect = localRect
        CalibrationStore.save(rect: localRect, ownerBundleID: window.owningApplication?.bundleIdentifier)

        // Guard against a second click re-entering this method while the
        // preview task below is still winding down.
        calibrateItem.isEnabled = false

        // The preview task may be suspended mid-await inside an XPC capture
        // call or Vision OCR that can't be preempted by cancellation, so it
        // will resume and touch `model` regardless. We must not close the
        // window or drop our references until that resumption has finished.
        Task { @MainActor [weak self] in
            guard let self else { return }
            await model.stopPreview()

            self.calibrationWindow?.detachFrameObservers()
            self.calibrationWindow?.orderOut(nil)
            self.calibrationWindow = nil
            self.calibrationModel = nil

            self.toggleItem.isEnabled = true
            self.calibrateItem.title = "Calibrate…"
            self.calibrateItem.action = #selector(self.startCalibration)
            self.calibrateItem.isEnabled = true
        }
    }

    private func toLocalRect(_ screenRect: CGRect, windowFrame: CGRect) -> CGRect {
        CGRect(
            x: screenRect.minX - windowFrame.minX,
            y: screenRect.minY - windowFrame.minY,
            width: screenRect.width,
            height: screenRect.height
        )
    }

    @objc private func toggleRunning() {
        switch pipeline.runState {
        case .idle, .stalled:
            guard let target = calibratedTarget else { return }
            toggleItem.isEnabled = false
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.pipeline.start(target: target)
                self.toggleItem.isEnabled = true
            }
        case .running:
            toggleItem.isEnabled = false
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.pipeline.stop()
                self.toggleItem.isEnabled = true
            }
        }
    }
}
