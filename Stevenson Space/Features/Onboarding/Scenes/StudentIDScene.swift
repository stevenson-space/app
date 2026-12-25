import SwiftUI

/// The ID tab: a barcode of light with a beam to run over it. The pattern is
/// made up, and the words say where the real one comes from.
struct StudentIDScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow

    var body: some View {
        OnboardingPage(height: 0.72) { _ in
            Color.clear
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
    }
}
