import Foundation

/// Bounds how far spoken Danish audio can fall behind the on-screen
/// subtitles over a long (90+ minute) viewing session.
///
/// Policy (see plan Section 5):
///  - Small fixed queue (currently-speaking + at most one queued-next).
///  - A new line arriving while the queue is full replaces the queued item
///    rather than growing the backlog.
///  - If the currently-speaking utterance has been queued/spoken too long
///    ago relative to a fresh line, cancel it and jump to the newest line.
///  - A `.cleared` event never interrupts in-flight speech - narration is
///    allowed to finish a sentence even after the caption fades.
actor SpeechQueueController {
    private let engine: SpeechEngine
    private let maxLagSeconds: TimeInterval

    private var queuedText: String?
    private var queuedEnqueuedAt: Date?
    private var currentlySpeakingSince: Date?
    private var speaking = false

    init(engine: SpeechEngine, maxLagSeconds: TimeInterval = 5) {
        self.engine = engine
        self.maxLagSeconds = maxLagSeconds
    }

    /// Must be called once after init to wire up the finish callback, since
    /// the callback needs to hop back into this actor.
    func start() {
        engine.onFinishedSpeaking = { [weak self] in
            Task { await self?.handleFinishedSpeaking() }
        }
    }

    func enqueue(_ text: String) async {
        if !speaking {
            await beginSpeaking(text)
            return
        }

        if let since = currentlySpeakingSince,
           Date().timeIntervalSince(since) > maxLagSeconds {
            engine.stopSpeaking()
            await beginSpeaking(text)
            return
        }

        queuedText = text
        queuedEnqueuedAt = Date()
    }

    private func beginSpeaking(_ text: String) async {
        speaking = true
        currentlySpeakingSince = Date()
        await engine.speak(text)
    }

    private func handleFinishedSpeaking() {
        speaking = false
        currentlySpeakingSince = nil

        guard let next = queuedText else { return }
        queuedText = nil
        queuedEnqueuedAt = nil
        Task { await beginSpeaking(next) }
    }
}
