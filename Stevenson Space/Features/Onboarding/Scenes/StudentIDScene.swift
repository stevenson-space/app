import SwiftUI

/// The ID tab: a barcode of light with a beam to run over it. Until it is
/// touched, the beam reads it once and the light answers with a tick. The
/// pattern is made up: the real one is added on the ID tab.
struct StudentIDScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isTouched = false

    var body: some View {
        OnboardingPage(height: 0.72, stageTouch: { point, _ in if point != nil { isTouched = true } }) { _ in
            // The light says it all.
            EmptyView()
        } words: {
            OnboardingWords(headline: "Your ID,\neven offline.",
                            detail: "It’s one tap away\non your Lock Screen.")
        } actions: {
            Group {
                Button("Personalize my schedule") { flow.goOn() }
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                // Adding it takes a screenshot from another app, so it waits
                // until the end rather than breaking off here.
                if model.studentID == nil {
                    Button {
                        flow.opensStudentID.toggle()
                        flow.feel.tick()
                    } label: {
                        ZStack {
                            setupLabel("Set up my ID after onboarding", symbol: "plus.circle", isShown: !flow.opensStudentID)
                            setupLabel("ID setup selected", symbol: "checkmark.circle.fill", isShown: flow.opensStudentID)
                        }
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
            guard flow.canPlay(.studentID) else { return }
            flow.feel.scan(for: 1.25)
            try? await Task.sleep(for: .seconds(1.3))
            await showTick()
        }
    }

    /// One of the two things that button says. Both are always there, each in its
    /// own place, and one is gone before the other comes in.
    private func setupLabel(_ title: String, symbol: String, isShown: Bool) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .scaleEffect(isShown || reduceMotion ? 1 : 0.5)
                .animation(isShown ? .spring(duration: 0.35, bounce: 0.4).delay(0.1) : .linear(duration: 0.01).delay(0.1), value: isShown)
        }
        .opacity(isShown ? 1 : 0)
        .animation(isShown ? .easeOut(duration: 0.2).delay(0.1) : .easeOut(duration: 0.1), value: isShown)
        .accessibilityHidden(!isShown)
    }

    private func showTick() async {
        guard flow.canPlay(.studentID) else { return }
        flow.stage.show(.tick, over: 0.6)
        flow.feel.succeed()
        try? await Task.sleep(for: .seconds(1.6))
        // Also once a finger has taken over, but not over the landing.
        guard flow.scene == .studentID, !flow.isLeaving else { return }
        flow.stage.show(.code, over: 0.8)
    }
}
