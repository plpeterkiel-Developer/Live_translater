import SwiftUI

/// Content of the calibration overlay: a draggable/resizable rectangle plus
/// a live OCR preview HUD, so the user can visually confirm the app is
/// reading the Danish subtitle line correctly before pressing Start.
struct CalibrationView: View {
    @ObservedObject var model: CalibrationModel

    var body: some View {
        ZStack {
            Rectangle()
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .background(Color.accentColor.opacity(0.08))

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Text(model.previewText.isEmpty ? "(listening for subtitle text...)" : model.previewText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(8)
                        .background(Color.black.opacity(0.75))
                        .cornerRadius(6)
                    Spacer()
                }
                .padding(.bottom, -36)
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    model.handleDrag(translation: value.translation)
                }
                .onEnded { _ in
                    model.commitDrag()
                }
        )
    }
}

/// Drives the calibration overlay: tracks the candidate rectangle in screen
/// coordinates and runs a faster preview-only OCR poll so the user gets
/// near-instant feedback while positioning it.
@MainActor
final class CalibrationModel: ObservableObject {
    @Published var frame: CGRect
    @Published var previewText: String = ""

    private var dragStartFrame: CGRect
    private let ocrEngine: OCREngine
    private var previewTask: Task<Void, Never>?
    private var windowID: CGWindowID?

    init(initialFrame: CGRect, ocrEngine: OCREngine = VisionOCREngine()) {
        self.frame = initialFrame
        self.dragStartFrame = initialFrame
        self.ocrEngine = ocrEngine
    }

    func handleDrag(translation: CGSize) {
        frame = dragStartFrame.offsetBy(dx: translation.width, dy: translation.height)
    }

    func commitDrag() {
        dragStartFrame = frame
    }

    /// Starts a faster (~500ms) preview-only poll against the given window,
    /// separate from the main pipeline's 300ms tick, active only during
    /// calibration.
    func startPreview(windowID: CGWindowID, localRect: CGRect) {
        self.windowID = windowID
        previewTask?.cancel()
        previewTask = Task { [weak self] in
            guard let self else { return }
            let capturer = ScreenCapturer(target: CaptureTarget(windowID: windowID, localRect: localRect))
            while !Task.isCancelled {
                do {
                    let image = try await capturer.captureCroppedImage()
                    let text = try await self.ocrEngine.recognizeText(in: image)
                    await MainActor.run { self.previewText = text }
                } catch {
                    // Ignore transient preview failures; this is just a HUD.
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func updatePreviewRect(_ localRect: CGRect) {
        guard let windowID else { return }
        startPreview(windowID: windowID, localRect: localRect)
    }

    func stopPreview() async {
        previewTask?.cancel()
        await previewTask?.value
        previewTask = nil
    }
}
