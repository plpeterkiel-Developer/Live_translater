import Foundation
import Vision
import CoreGraphics

/// OCR backend built on Apple's Vision framework (`VNRecognizeTextRequest`).
///
/// Vision's documented supported-language list for text recognition does not
/// clearly include Danish, unlike its audio/translation frameworks. Phase 0 of
/// the build plan validates accuracy empirically against real subtitle
/// screenshots before the rest of the pipeline depends on this engine — see
/// `Tests/LiveTranslaterTests/OCRAccuracyTests.swift`. `languageCandidates`
/// exists so that harness can sweep language-code options; production code
/// should default to whichever candidate wins that test.
struct VisionOCREngine: OCREngine {
    /// Language codes to try, in priority order. Vision uses the first
    /// candidate it reports as supported for the installed Vision revision.
    var languageCandidates: [String]
    var usesLanguageCorrection: Bool
    var minimumTextHeight: Float

    init(
        languageCandidates: [String] = ["da-DK", "da", "nb-NO"],
        usesLanguageCorrection: Bool = true,
        minimumTextHeight: Float = 0.05
    ) {
        self.languageCandidates = languageCandidates
        self.usesLanguageCorrection = usesLanguageCorrection
        self.minimumTextHeight = minimumTextHeight
    }

    func recognizeText(in image: CGImage) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let results = request.results as? [VNRecognizedTextObservation] ?? []
                let lines = results.compactMap { $0.topCandidates(1).first?.string }
                continuation.resume(returning: lines.joined(separator: "\n"))
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = usesLanguageCorrection
            request.minimumTextHeight = minimumTextHeight

            let supported = (try? VNRecognizeTextRequest.supportedRecognitionLanguages(
                for: .accurate,
                revision: VNRecognizeTextRequest.currentRevision
            )) ?? []
            let supportedCodes = Set(supported)
            let chosen = languageCandidates.first { supportedCodes.contains($0) }
            request.recognitionLanguages = chosen.map { [$0] } ?? languageCandidates

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
