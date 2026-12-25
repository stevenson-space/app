import ScheduleKit
import SwiftUI

/// Asking Siri, as a voice of light. The questions are App Shortcut phrases and
/// the answers are the ones the app gives, about the student's own classes.
struct SiriScene: View {
    private struct Exchange {
        let question, answer: String
    }

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var turn = 0
    /// How many words of the question and the answer have been said.
    @State private var asked = 0
    @State private var answered = 0

    var body: some View {
        let exchanges = exchanges
        let exchange = exchanges[min(turn, exchanges.count - 1)]

        OnboardingPage(height: 0.88) { metrics in
            ZStack {
                line("“\(exchange.question)”", said: asked, metrics: metrics)
                    .opacity(0.72)
                    .frame(maxHeight: metrics.unit * 0.2, alignment: .bottom)
                    .position(metrics.point(0, 0.30))
                line(exchange.answer, said: answered, metrics: metrics)
                    .fontWeight(.medium)
                    .frame(maxHeight: metrics.unit * 0.2, alignment: .top)
                    .position(metrics.point(0, -0.30))
            }
            .id(turn)
            .transition(.opacity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("For example, you ask: \(exchange.question)")
            .accessibilityValue("Siri answers: \(exchange.answer)")
        } words: {
            OnboardingWords(headline: "Ask Siri\nabout your day.",
                            detail: "Nothing to set up. Your shortcuts are in Spotlight and the Shortcuts app too.")
        } actions: {
            Button("Continue") { flow.go(to: .alerts) }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .onAppear { flow.stage.speak(0.12, answering: false) }
        .task { await talk(exchanges) }
    }

    /// All of it holds its place from the start, so nothing moves as it is said.
    private func line(_ text: String, said: Int, metrics: StageMetrics) -> some View {
        let words = text.split(separator: " ")
        let shown = words.prefix(said).joined(separator: " ")
        let hidden = words.dropFirst(said).joined(separator: " ")
        return Text("\(Text(shown))\(Text(shown.isEmpty || hidden.isEmpty ? "" : " "))\(Text(hidden).foregroundStyle(.clear))")
            .font(.system(size: metrics.unit * 0.052))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .frame(width: metrics.unit * 0.86)
    }

    // MARK: - Talking

    private func talk(_ exchanges: [Exchange]) async {
        guard !reduceMotion, !voiceOver else {
            (asked, answered) = (.max, .max)
            return flow.stage.speak(0.5, answering: true)
        }
        try? await Task.sleep(for: .seconds(1.2))
        for index in exchanges.indices {
            guard await flow.canPlay(.siri) else { return }
            if index > 0 {
                withAnimation(.easeInOut(duration: 0.35)) { (turn, asked, answered) = (index, 0, 0) }
                try? await Task.sleep(for: .seconds(0.4))
            }
            await say(exchanges[index].question, answering: false)
            try? await Task.sleep(for: .seconds(0.55))
            await say(exchanges[index].answer, answering: true)
            guard index < exchanges.count - 1 else { return }
            try? await Task.sleep(for: .seconds(2.2))
        }
    }

    private func say(_ text: String, answering: Bool) async {
        for (index, word) in text.split(separator: " ").enumerated() {
            guard await flow.canPlay(.siri) else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                if answering { answered = index + 1 } else { asked = index + 1 }
            }
            flow.stage.speak(index.isMultiple(of: 2) ? 1 : 0.7, answering: answering)
            flow.feel.word()
            // Longer words take longer to say.
            try? await Task.sleep(for: .seconds(0.09 + 0.018 * Double(word.count)))
        }
        if await flow.canPlay(.siri) { flow.stage.speak(answering ? 0.3 : 0.12, answering: answering) }
    }

    // MARK: - What is said

    private var exchanges: [Exchange] {
        var all: [Exchange] = []
        if let sample = SampleClass(in: model) {
            all.append(Exchange(question: "What’s my next class in Stevenson Space?",
                                answer: "Next is \(IntentScheduleContext.summary(sample.block, timeFormat: model.config.timeFormat))"))
        }
        let day = model.preferredLunchDay(startingAt: model.today)
        if let section = model.lunchMenu(for: day)?.sections.first {
            all.append(Exchange(question: "What’s for lunch in Stevenson Space?",
                                answer: "Lunch for \(TimeDisplay.shortDayLabel(day)). \(section.station.title): \(section.items.joined(separator: ", "))"))
        }
        return all.isEmpty ? [Exchange(question: "Show my student ID in Stevenson Space.", answer: "")] : all
    }
}
