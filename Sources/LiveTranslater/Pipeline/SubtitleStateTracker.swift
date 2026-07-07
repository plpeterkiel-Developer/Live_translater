import Foundation

/// Semantic events emitted by `SubtitleStateTracker`, decoupled from raw OCR
/// noise: only a genuinely new line or a genuinely cleared subtitle.
enum SubtitleEvent: Equatable {
    case newLine(String)
    case cleared
}

/// Debounces raw, noisy per-tick OCR output into stable subtitle-line
/// transitions.
///
/// Three things this guards against:
///  - Re-triggering on a line that's still on screen (every ~300ms tick would
///    otherwise re-read identical text).
///  - Minor OCR jitter producing near-duplicate strings for the same line
///    (anti-aliasing/frame timing noise), which should not count as a change.
///  - A single garbled OCR frame during a subtitle's fade-in/out transition,
///    which should not be spoken nor treated as "cleared" on its own.
actor SubtitleStateTracker {
    private var currentStableText: String = ""
    private var pendingText: String?
    private var pendingStreak: Int = 0
    private var emptyStreak: Int = 0

    /// Consecutive matching ticks required before committing to a new line,
    /// and consecutive blank ticks required before treating it as cleared.
    private let confirmationTicks: Int

    init(confirmationTicks: Int = 2) {
        self.confirmationTicks = confirmationTicks
    }

    /// Feed one tick's raw OCR result (may be empty). Returns an event only
    /// on an actual state transition.
    func ingest(_ raw: String) -> SubtitleEvent? {
        let normalized = Self.normalize(raw)

        if normalized.isEmpty {
            pendingText = nil
            pendingStreak = 0
            emptyStreak += 1
            if emptyStreak >= confirmationTicks, !currentStableText.isEmpty {
                currentStableText = ""
                return .cleared
            }
            return nil
        }
        emptyStreak = 0

        if Self.isSimilar(normalized, currentStableText) {
            return nil
        }

        if let pending = pendingText, Self.isSimilar(normalized, pending) {
            pendingStreak += 1
            if pendingStreak >= confirmationTicks - 1 {
                currentStableText = normalized
                pendingText = nil
                pendingStreak = 0
                return .newLine(normalized)
            }
            return nil
        }

        pendingText = normalized
        pendingStreak = 0
        return nil
    }

    static func normalize(_ text: String) -> String {
        text
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Two strings count as "the same line" if their edit distance is within
    /// a length-scaled tolerance, so short lines aren't over-matched and long
    /// lines tolerate a couple of stray OCR character errors.
    static func isSimilar(_ a: String, _ b: String) -> Bool {
        guard !a.isEmpty, !b.isEmpty else { return a == b }
        let distance = levenshteinDistance(a, b)
        let tolerance = max(2, max(a.count, b.count) / 8)
        return distance <= tolerance
    }

    static func levenshteinDistance(_ a: String, _ b: String) -> Int {
        let a = Array(a)
        let b = Array(b)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)

        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                if a[i - 1] == b[j - 1] {
                    current[j] = previous[j - 1]
                } else {
                    current[j] = 1 + min(previous[j - 1], previous[j], current[j - 1])
                }
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}
