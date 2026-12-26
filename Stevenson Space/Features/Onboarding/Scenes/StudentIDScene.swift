import SwiftUI

/// The ID tab: a barcode of light with a beam to run over it. Until it is
/// touched, the beam reads it once and the light answers with a tick. The
/// pattern is made up, and the words say where the real one comes from.
struct StudentIDScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isTouched = false
    @State private var isScanned = false

    var body: some View {
        OnboardingPage(height: 0.72, stageTouch: { point, _ in if point != nil { isTouched = true } }) { metrics in
            // So the tick isn't taken for an ID already added.
            Text("Scanned")
                .font(.title3.weight(.medium))
                .foregroundStyle(.white)
                .opacity(isScanned ? 1 : 0)
                .offset(y: isScanned || reduceMotion ? 0 : 8)
                .position(metrics.point(0, -0.24))
                .accessibilityHidden(true)
        } words: {
            OnboardingWords(headline: "Your ID,\non your phone.",
                            detail: "Add it once from Infinite Campus,\nthen scan your phone, not your card.")
        } actions: {
            Group {
                Button("Continue") { flow.go(to: .lunch) }
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                // Adding it takes a screenshot from another app, so it waits
                // until the end rather than breaking off here.
                if model.studentID == nil {
                    Button {
                        flow.opensStudentID.toggle()
                        flow.feel.tick()
                    } label: {
                        Label(flow.opensStudentID ? "We’ll open it at the end" : "Add mine at the end",
                              systemImage: flow.opensStudentID ? "checkmark.circle.fill" : "plus.circle")
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .buttonStyle(OnboardingQuietButtonStyle())
                    .accessibilityAddTraits(flow.opensStudentID ? .isSelected : [])
                }
            }
            .arrives(after: 0.5)
        }
        .task(id: isTouched) {
            guard !isTouched else { return }
            try? await Task.sleep(for: .seconds(0.9))
            guard !Task.isCancelled, flow.scene == .studentID, flow.drag == 0 else { return }
            flow.feel.scan(for: 1.25)
            try? await Task.sleep(for: .seconds(1.3))
            await showTick()
        }
    }

    private func showTick() async {
        // A page being turned has the light already.
        guard !Task.isCancelled, flow.scene == .studentID, flow.drag == 0 else { return }
        flow.stage.show(.tick, over: 0.6)
        flow.feel.succeed()
        withAnimation(.smooth(duration: 0.4).delay(0.25)) { isScanned = true }
        try? await Task.sleep(for: .seconds(1.6))
        withAnimation(.easeOut(duration: 0.2)) { isScanned = false }
        guard flow.scene == .studentID, flow.drag == 0 else { return }
        flow.stage.show(.code, over: 0.8)
    }
}
