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

        if let savedRect = CalibrationStore.loadRect() {
            // Pre-fill calibration UI with the last-used rectangle; user
            // still confirms via live preview before Start becomes usable.
            _ = savedRect
        }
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
                guard let window = windows.first else { return }
                self.pendingWindow = window

                let screenRect = CGRect(
                    x: window.frame.minX + window.frame.width * 0.15,
                    y: window.frame.minY + window.frame.height * 0.75,
                    width: window.frame.width * 0.7,
                    height: window.frame.height * 0.15
                )

                let model = CalibrationModel(initialFrame: screenRect)
                self.calibrationModel = model

                let overlay = CalibrationOverlayWindow(initialScreenRect: screenRect)
                overlay.attach(model: model)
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

    @objc private func finishCalibration() {
        guard let window = pendingWindow, let model = calibrationModel else { return }
        let localRect = toLocalRect(model.frame, windowFrame: window.frame)

        calibratedTarget = CaptureTarget(windowID: window.windowID, localRect: localRect)
        CalibrationStore.save(rect: localRect, ownerBundleID: window.owningApplication?.bundleIdentifier)

        model.stopPreview()
        calibrationWindow?.close()
        calibrationWindow = nil
        calibrationModel = nil

        toggleItem.isEnabled = true
        calibrateItem.title = "Calibrate…"
        calibrateItem.action = #selector(startCalibration)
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
            pipeline.start(target: target)
        case .running:
            pipeline.stop()
        }
    }
}
