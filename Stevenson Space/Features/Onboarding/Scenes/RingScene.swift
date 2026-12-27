import ScheduleKit
import SwiftUI

/// The countdown, already running: the present moment during school, and one
/// from the next school day outside it, so there is always a bell on the way.
struct RingScene: View {
    static let height: CGFloat = 0.78

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    /// When a previewed moment started counting down.
    @State private var previewStart = Date.now

    var body: some View {
        let present = RingMoment.now(in: model)
        let moment = present ?? .preview(in: model, startingAt: previewStart)

        OnboardingPage(height: Self.height) { metrics in
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let remaining = max(moment.end.timeIntervalSince(context.date), 0)
                VStack(spacing: metrics.unit * 0.012) {
                    Text(TimeDisplay.countdown(remaining))
                        .font(.system(size: metrics.unit * 0.145, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.snappy, value: context.date)
                    Text(moment.label)
                        .font(.system(size: metrics.unit * 0.042))
                        .foregroundStyle(Color(red: 0.87, green: 0.76, blue: 0.58))
                    if present == nil {
                        Text("Example countdown")
                            .font(.system(size: max(metrics.unit * 0.032, 11)))
                            .foregroundStyle(.white.opacity(0.6))
                            .padding(.top, metrics.unit * 0.012)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel((present == nil ? "Example countdown: " : "") + "\(TimeDisplay.spokenDuration(remaining)) \(moment.label)")
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: metrics.unit * 0.46)
            .foregroundStyle(.white)
            .arrives(after: 0.25)
        } words: {
            OnboardingWords(headline: "When’s\nthe bell?")
        } actions: {
            Button("Continue") { flow.go(to: .day) }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .onChange(of: moment, initial: true) {
            flow.stage.setRing(from: moment.start, to: moment.end)
        }
        .task(id: moment.end) {
            // A preview left on screen reaches its bell. Start it over rather
            // than leave the countdown at zero.
            try? await Task.sleep(for: .seconds(max(moment.end.timeIntervalSinceNow, 0) + 1))
            if !Task.isCancelled { previewStart = .now }
        }
    }
}

/// A stretch of the day being counted down, on the wall clock.
struct RingMoment: Equatable {
    var start: Date
    var end: Date
    var label: String

    /// The present, when there is a bell to count down to.
    static func now(in model: AppModel) -> RingMoment? {
        moment(for: model.currentState, shiftedBy: -model.displayOffset)
    }

    /// Part-way through the second block of the next school day, or of a
    /// Standard day when none is in reach, as in the middle of summer.
    static func preview(in model: AppModel, startingAt start: Date) -> RingMoment {
        let upcoming = model.nextSchoolDay.flatMap { $0.moments.isEmpty ? nil : $0 }
        let timeline = upcoming ?? model.notificationPreviewDay(running: .standard)
        guard let span = timeline.moments.dropFirst().first ?? timeline.moments.first else {
            return RingMoment(start: start, end: start.addingTimeInterval(3000), label: "until the bell")
        }
        let instant = span.start.addingTimeInterval((span.end.timeIntervalSince(span.start) * 0.62).rounded(.down))
        return moment(for: momentState(at: instant, in: timeline), shiftedBy: start.timeIntervalSince(instant))
            ?? RingMoment(start: start, end: start.addingTimeInterval(3000), label: "until the bell")
    }

    private static func moment(for state: MomentState, shiftedBy offset: TimeInterval) -> RingMoment? {
        let (start, end, label): (Date, Date, String)
        switch state {
        case .beforeSchool(let first):
            (start, end, label) = (first.start.addingTimeInterval(-3600), first.start, "until school starts")
        case .inBlock(let current, _):
            (start, end) = (current.start, current.end)
            label = current.role == .free ? "left of free time" : "left in \(current.displayName)"
        case .passing(let from, let to, _):
            (start, end, label) = (from.end, to.start, "until \(to.displayName)")
        default:
            return nil
        }
        return RingMoment(start: start.addingTimeInterval(offset), end: end.addingTimeInterval(offset), label: label)
    }
}
