import MetalKit
import SwiftUI

/// The light, full screen. One of these stays up behind every scene.
struct LightView: UIViewRepresentable {
    let stage: LightStage
    let isRunning: Bool
    /// Called once the light can be drawn, or straight away if it never can.
    let ready: () -> Void

    func makeCoordinator() -> LightRenderer? {
        LightRenderer(stage: stage)
    }

    func makeUIView(context: Context) -> MetalView {
        let view = MetalView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .black
        view.autoResizeDrawable = false
        view.isPaused = true
        guard let renderer = context.coordinator else {
            Task { ready() }
            return view
        }
        view.device = renderer.device
        view.delegate = renderer
        Task {
            try? await renderer.prepare(drawableFormat: view.colorPixelFormat)
            ready()
        }
        return view
    }

    func updateUIView(_ view: MetalView, context: Context) {
        let reduceMotion = context.environment.accessibilityReduceMotion
        if stage.isCalm != reduceMotion { stage.isCalm = reduceMotion }
        context.coordinator?.setTiltEnabled(isRunning && !reduceMotion)
        view.isPaused = !isRunning
    }

    static func dismantleUIView(_ view: MetalView, coordinator: LightRenderer?) {
        view.isPaused = true
        coordinator?.setTiltEnabled(false)
        view.delegate = nil
    }

    final class MetalView: MTKView {
        override func layoutSubviews() {
            super.layoutSubviews()
            // Soft light looks the same at 2x as at 3x, for less than half the work.
            let scale = min(traitCollection.displayScale, 2)
            let size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
            if size != drawableSize { drawableSize = size }
        }

        override var isOpaque: Bool {
            didSet { backgroundColor = isOpaque ? .black : .clear }
        }
    }
}
