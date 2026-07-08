import Foundation
import AVFAudio

/// Speaks Danish text aloud on-device. Kept behind a protocol so a different
/// TTS backend (e.g. a local neural engine) could be swapped in later without
/// touching the queueing/pipeline logic.
protocol SpeechEngine: Sendable {
    func speak(_ text: String) async
    func stopSpeaking()
    var isSpeaking: Bool { get async }
    /// Called when the currently-speaking utterance finishes naturally.
    var onFinishedSpeaking: (@Sendable () -> Void)? { get set }
}

/// `AVSpeechSynthesizer`-based Danish speech engine.
///
/// macOS ships a default compact Danish voice, so this works with no
/// downloads on first run. If the user has downloaded an Enhanced/Premium
/// quality Danish voice via System Settings > Accessibility > Spoken
/// Content, it's preferred automatically.
final class AVSpeechEngine: NSObject, SpeechEngine, @unchecked Sendable {
    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice?
    var onFinishedSpeaking: (@Sendable () -> Void)?

    override init() {
        self.voice = Self.selectDanishVoice()
        super.init()
        synthesizer.delegate = self
    }

    static func selectDanishVoice() -> AVSpeechSynthesisVoice? {
        let danishVoices = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("da") }

        let enhanced = danishVoices.first {
            $0.quality == .enhanced || $0.quality == .premium
        }
        return enhanced ?? danishVoices.first ?? AVSpeechSynthesisVoice(language: "da-DK")
    }

    func speak(_ text: String) async {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        // Slightly slower and higher-pitched than default for a gentler,
        // more child-suited read. Doesn't fix a Compact-tier voice's
        // inherently robotic texture — only a higher-quality installed
        // voice does that (see README's Enhanced-voice note).
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.92
        utterance.pitchMultiplier = 1.1
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    var isSpeaking: Bool {
        get async { synthesizer.isSpeaking }
    }
}

extension AVSpeechEngine: AVSpeechSynthesizerDelegate {
    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        onFinishedSpeaking?()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        onFinishedSpeaking?()
    }
}
