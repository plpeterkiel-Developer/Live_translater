import Foundation
import CoreGraphics

/// Orchestrates the capture -> OCR -> debounce -> speech tick loop, and
/// publishes lightweight state for the menu-bar UI to observe.
@MainActor
final class PipelineController: ObservableObject {
    enum RunState: Equatable {
        case idle
        case running
        case stalled(String)
    }

    @Published private(set) var runState: RunState = .idle
    @Published private(set) var lastSpokenLine: String = ""

    private let pollInterval: Duration = .milliseconds(300)
    private let maxConsecutiveFailures = 5

    private var capturer: ScreenCapturer?
    private let ocrEngine: OCREngine
    private let tracker = SubtitleStateTracker()
    private let speechQueue: SpeechQueueController

    private var tickTask: Task<Void, Never>?
    private var consecutiveFailures = 0

    init(ocrEngine: OCREngine = VisionOCREngine(), speechEngine: SpeechEngine = AVSpeechEngine()) {
        self.ocrEngine = ocrEngine
        self.speechQueue = SpeechQueueController(engine: speechEngine)
    }

    func start(target: CaptureTarget) async {
        await stop()

        let capturer = ScreenCapturer(target: target)
        self.capturer = capturer
        consecutiveFailures = 0
        runState = .running

        tickTask = Task { [weak self] in
            await self?.speechQueue.start()
            while let self, !Task.isCancelled {
                await self.tick(capturer: capturer)
                try? await Task.sleep(for: self.pollInterval)
            }
        }
    }

    func stop() async {
        tickTask?.cancel()
        await tickTask?.value
        tickTask = nil
        capturer = nil
        runState = .idle
    }

    private func tick(capturer: ScreenCapturer) async {
        do {
            let image = try await capturer.captureCroppedImage()
            let text = try await ocrEngine.recognizeText(in: image)
            consecutiveFailures = 0
            if case .stalled = runState {
                runState = .running
            }

            if let event = await tracker.ingest(text) {
                switch event {
                case .newLine(let line):
                    lastSpokenLine = line
                    await speechQueue.enqueue(line)
                case .cleared:
                    break
                }
            }
        } catch {
            consecutiveFailures += 1
            if consecutiveFailures >= maxConsecutiveFailures {
                runState = .stalled(error.localizedDescription)
            }
        }
    }
}
