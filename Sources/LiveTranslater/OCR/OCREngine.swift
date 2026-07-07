import Foundation
import CoreGraphics

/// Recognizes on-screen subtitle text from a captured image.
///
/// Kept as a protocol so the OCR backend can be swapped (e.g. Vision -> Tesseract)
/// without touching the rest of the pipeline, per the Phase 0 de-risking decision.
protocol OCREngine: Sendable {
    func recognizeText(in image: CGImage) async throws -> String
}

enum OCREngineError: Error {
    case requestFailed(String)
}
