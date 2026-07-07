import XCTest
@testable import LiveTranslater

/// Phase 0 de-risking harness: measures Vision's Danish OCR accuracy against
/// real subtitle screenshots before the rest of the pipeline is built on top
/// of it (see plan Section 2 and the README's Phase 0 instructions).
///
/// This test is a no-op until you supply real screenshots: capture ~20-30
/// Danish subtitle frames from an actual documentary in Safari/Chrome, drop
/// them as PNGs into `DevAssets/sample_subtitle_screenshots/`, and add a
/// matching `<name>.txt` ground-truth transcript next to each PNG (same
/// basename). Then run this test to get a go/no-go accuracy read before
/// building Phase 1+.
final class OCRAccuracyTests: XCTestCase {
    func testDanishOCRAccuracyAgainstSampleScreenshots() async throws {
        let fixturesURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // LiveTranslaterTests
            .deletingLastPathComponent() // Tests
            .appendingPathComponent("DevAssets/sample_subtitle_screenshots")

        let fm = FileManager.default
        guard let pngs = try? fm.contentsOfDirectory(at: fixturesURL, includingPropertiesForKeys: nil)
            .filter({ $0.pathExtension.lowercased() == "png" }),
            !pngs.isEmpty else {
            throw XCTSkip("No sample screenshots found in DevAssets/sample_subtitle_screenshots - add real Danish subtitle captures + ground-truth .txt files before running this Phase 0 gate.")
        }

        let candidateConfigs: [(name: String, engine: VisionOCREngine)] = [
            ("da-DK, correction on", VisionOCREngine(languageCandidates: ["da-DK"], usesLanguageCorrection: true)),
            ("da-DK, correction off", VisionOCREngine(languageCandidates: ["da-DK"], usesLanguageCorrection: false)),
            ("da, correction on", VisionOCREngine(languageCandidates: ["da"], usesLanguageCorrection: true)),
            ("nb-NO, correction on", VisionOCREngine(languageCandidates: ["nb-NO"], usesLanguageCorrection: true)),
            ("automatic", VisionOCREngine(languageCandidates: [], usesLanguageCorrection: true))
        ]

        for config in candidateConfigs {
            var totalDistance = 0
            var totalLength = 0

            for pngURL in pngs {
                let txtURL = pngURL.deletingPathExtension().appendingPathExtension("txt")
                guard let groundTruth = try? String(contentsOf: txtURL, encoding: .utf8) else {
                    continue
                }
                guard let dataProvider = CGDataProvider(url: pngURL as CFURL),
                      let image = CGImage(
                        pngDataProviderSource: dataProvider,
                        decode: nil,
                        shouldInterpolate: true,
                        intent: .defaultIntent
                      ) else {
                    continue
                }

                let recognized = try await config.engine.recognizeText(in: image)
                let normalizedTruth = SubtitleStateTracker.normalize(groundTruth)
                let normalizedRecognized = SubtitleStateTracker.normalize(recognized)

                totalDistance += SubtitleStateTracker.levenshteinDistance(normalizedRecognized, normalizedTruth)
                totalLength += max(normalizedTruth.count, 1)
            }

            let errorRate = totalLength > 0 ? Double(totalDistance) / Double(totalLength) : 1.0
            print("[OCRAccuracyTests] \(config.name): character error rate = \(String(format: "%.1f%%", errorRate * 100))")
        }
    }
}
