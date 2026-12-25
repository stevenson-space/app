import ScheduleKit
import SwiftUI

/// Asking Siri, as a voice of light, one question after another. They are App
/// Shortcut phrases, and the answers are the ones the app gives, about the
/// student's own classes. The student ID has none: the light becomes the barcode
/// that the app opens on.
struct SiriScene: View {
    private struct Exchange {
        let question: String
        let answer: String?
    }

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var exchange: Exchange?
    /// How many exchanges there have been before this one.
    @State private var turn = 0
    /// How many words of the question and the answer have been said.
    @State private var asked = 0
    @State private var answered = 0

    var body: some View {
        OnboardingPage(height: 0.88) { metrics in
            if let exchange {
                // VoiceOver stays on this one, and goes through them at its own pace.
                ZStack {
                    ZStack {
                        line("“\(exchange.question)”", said: asked, metrics: metrics)
                            .opacity(0.72)
                            .frame(maxHeight: metrics.unit * 0.2, alignment: .bottom)
                            // Clear of the barcode.
                            .position(metrics.point(0, 0.325))
                        line(exchange.answer ?? "", said: answered, metrics: metrics)
                            .fontWeight(.medium)
                            .frame(maxHeight: metrics.unit * 0.2, alignment: .top)
                            .position(metrics.point(0, -0.30))
                    }
                    .id(turn)
                    .transition(.opacity)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("For example, you ask: \(exchange.question)")
                .accessibilityValue(exchange.answer.map { "Siri answers: \($0)" } ?? "Your ID barcode opens, ready to scan.")
                .accessibilityAdjustableAction { direction in
                    move(by: direction == .increment ? 1 : -1)
                    (asked, answered) = (.max, .max)
                }
            }
        } words: {
            OnboardingWords(headline: "Ask Siri\nabout your day.",
                            detail: "Nothing to set up. Your shortcuts are in Spotlight and the Shortcuts app too.")
        } actions: {
            Button("Continue") { flow.go(to: .alerts) }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .onAppear {
            exchange = exchanges.first
            flow.stage.speak(0.12, answering: false)
        }
        .task { await talk() }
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

    /// Goes on to the next question, or back to the last. The list is made anew
    /// each time, as the lunch menu may have arrived since.
    private func move(by step: Int) {
        let exchanges = exchanges
        let index = exchanges.firstIndex { $0.question == exchange?.question } ?? 0
        withAnimation(.easeInOut(duration: 0.35)) {
            turn += 1
            exchange = exchanges[(index + step + exchanges.count) % exchanges.count]
            (asked, answered) = (0, 0)
        }
    }

    /// Goes round the questions for as long as the student stays.
    private func talk() async {
        guard !voiceOver else {
            (asked, answered) = (.max, .max)
            return flow.stage.speak(0.5, answering: true)
        }
        try? await Task.sleep(for: .seconds(1.2))
        while let exchange, await flow.canPlay(.siri) {
            await say(exchange.question, answering: false)
            try? await Task.sleep(for: .seconds(0.55))
            if let answer = exchange.answer {
                await say(answer, answering: true)
                // Said all at once, it takes longer to read.
                try? await Task.sleep(for: .seconds(reduceMotion ? 4 : 2))
            } else {
                await openStudentID()
            }
            guard await flow.canPlay(.siri) else { return }
            move(by: 1)
            flow.stage.speak(reduceMotion ? 0.5 : 0.12, answering: false)
            try? await Task.sleep(for: .seconds(0.4))
        }
    }

    /// Felt the first time round only, or it would tap for as long as this is left open.
    private var isFelt: Bool { turn < exchanges.count }

    private func openStudentID() async {
        guard await flow.canPlay(.siri) else { return }
        flow.stage.show(.code, over: 0.75)
        try? await Task.sleep(for: .seconds(0.7))
        guard await flow.canPlay(.siri) else { return }
        if isFelt { flow.feel.snap() }
        try? await Task.sleep(for: .seconds(1.9))
        guard await flow.canPlay(.siri) else { return }
        flow.stage.show(.voice, over: 0.75)
        try? await Task.sleep(for: .seconds(0.4))
    }

    private func say(_ text: String, answering: Bool) async {
        guard !reduceMotion else {
            guard await flow.canPlay(.siri) else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                if answering { answered = .max } else { asked = .max }
            }
            return flow.stage.speak(0.5, answering: answering)
        }
        let isFelt = isFelt
        for (index, word) in text.split(separator: " ").enumerated() {
            guard await flow.canPlay(.siri) else { return }
            withAnimation(.easeOut(duration: 0.18)) {
                if answering { answered = index + 1 } else { asked = index + 1 }
            }
            flow.stage.speak(index.isMultiple(of: 2) ? 1 : 0.7, answering: answering)
            if isFelt { flow.feel.word() }
            // Longer words take longer to say.
            try? await Task.sleep(for: .seconds(0.09 + 0.018 * Double(word.count)))
        }
        if await flow.canPlay(.siri) { flow.stage.speak(answering ? 0.3 : 0.12, answering: answering) }
    }

    // MARK: - What is said

    private var exchanges: [Exchange] {
        var all: [Exchange] = []
        let sample = SampleClass(in: model)
        if let sample {
            all.append(Exchange(question: "What’s my next class in Stevenson Space?",
                                answer: "Next is \(IntentScheduleContext.summary(sample.block, timeFormat: model.config.timeFormat))"))
        }
        let day = model.preferredLunchDay(startingAt: model.today)
        if let section = model.lunchMenu(for: day)?.sections.first {
            all.append(Exchange(question: "What’s for lunch in Stevenson Space?",
                                answer: "Lunch for \(TimeDisplay.shortDayLabel(day)). \(section.station.title): \(section.items.joined(separator: ", "))"))
        }
        all.append(Exchange(question: "Show my student ID in Stevenson Space.", answer: nil))
        if let sample {
            // The period before that class, unless it is the first of the day.
            let blocks = model.notificationPreviewDay(running: .standard).blocks
            let current = blocks.last { $0.end <= sample.block.start } ?? sample.block
            all.append(Exchange(question: "What period is it in Stevenson Space?",
                                answer: IntentScheduleContext.summary(current, timeFormat: model.config.timeFormat)))
        }
        all.append(Exchange(question: "What’s today’s schedule type in Stevenson Space?",
                            answer: IntentScheduleContext.scheduleSummary(model.todayTimeline)))
        return all
    }
}
