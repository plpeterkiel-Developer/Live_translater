import Foundation
import CoreGraphics

/// Persists the last-used calibration purely as a convenience starting point
/// for the next session - the user always re-confirms via the live OCR
/// preview before pressing Start, since a stale saved region could silently
/// point at nothing.
enum CalibrationStore {
    private static let rectKey = "LiveTranslater.lastCalibrationRect"
    private static let bundleIDKey = "LiveTranslater.lastCalibrationBundleID"

    static func save(rect: CGRect, ownerBundleID: String?) {
        let defaults = UserDefaults.standard
        defaults.set(
            ["x": rect.origin.x, "y": rect.origin.y, "w": rect.size.width, "h": rect.size.height],
            forKey: rectKey
        )
        defaults.set(ownerBundleID, forKey: bundleIDKey)
    }

    static func loadRect() -> CGRect? {
        guard let dict = UserDefaults.standard.dictionary(forKey: rectKey) as? [String: Double],
              let x = dict["x"], let y = dict["y"], let w = dict["w"], let h = dict["h"] else {
            return nil
        }
        return CGRect(x: x, y: y, width: w, height: h)
    }

    static func loadOwnerBundleID() -> String? {
        UserDefaults.standard.string(forKey: bundleIDKey)
    }
}
