import ScheduleKit
import SwiftUI

/// Where lunch sits is the one part of a schedule that moves the bells, so it
/// is asked first. 4th, 5th and 6th period hang there as worlds; the chosen one
/// turns gold, and parts into its halves for a half-period lunch. Each answer
/// is saved as it is given.
struct LunchScene: View {
    private static let gold = Color(red: 1, green: 0.80, blue: 0.45)

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// The schedule as it was before the first choice here. Every choice starts
    /// from it, so trying one period and going back leaves the others as they were.
    @State private var original: UserConfig?

    private var placement: LunchPlacement? { model.config.lunchPlacement }

    var body: some View {
        let placement = placement
        // Tall enough for the header to clear the chosen planet on a short screen.
        OnboardingPage(height: 0.62) { metrics in
            worlds(placement, metrics: metrics)
                .overlay(alignment: .top) {
                    // What this is about, for eyes that go to the planets first.
                    Text("Lunch")
                        .font(.title2.weight(.light))
                        .foregroundStyle(.white)
                        // The headline below is what VoiceOver starts from.
                        .accessibilityHidden(true)
                }
                .arrives(after: 0.55)
        } words: {
            VStack(spacing: 16) {
                if let placement {
                    portionPicker(placement)
                        .padding(.horizontal, 20)
                        // Its choices move as one while the words change size.
                        .geometryGroup()
                        .transition(.opacity)
                }
                let question = question(placement)
                OnboardingWords(headline: question, size: 38, detail: detail(placement))
                    .id(question)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.15))))
                if let placement, placement.remainingHalf != nil {
                    otherHalfPicker(placement)
                        .padding(.horizontal, 20)
                        .geometryGroup()
                        .transition(.opacity)
                        // Read straight after its question, as the headline is read first.
                        .accessibilityElement(children: .contain)
                        .accessibilitySortPriority(1)
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.4), value: placement)
            // Only when the words move over for another question.
            .fadesInPlace(on: [placement != nil, placement?.remainingHalf != nil])
        } actions: {
            Button("Continue") { flow.goOn() }
                .buttonStyle(OnboardingPrimaryButtonStyle(isQuiet: placement == nil))
                .arrives(after: 0.5)
        }
        .onChange(of: placement, initial: true) { old, new in
            let half: Float? = switch new?.portion {
            case .a: -1
            case .b: 1
            default: nil
            }
            flow.stage.setLunch(period: new?.period, half: half)
            if old != new { flow.feel.snap() }
        }
    }

    /// Half a period for lunch leaves the other half to ask about.
    private func question(_ placement: LunchPlacement?) -> String {
        guard let placement, let remaining = placement.remainingHalf else { return "When’s your lunch?" }
        return "What do you do in \(placement.period)\(remaining.rawValue)?"
    }

    private func detail(_ placement: LunchPlacement?) -> String? {
        guard let placement else {
            guard let saved = model.config.lunch else { return nil }
            return "Your lunch is saved in \(saved.displayName). Pick a new period or continue to keep it."
        }
        guard let remaining = placement.remainingHalf else { return "The lunch menus are in the app too." }
        return otherHalfSummary(placement, halfName: "\(placement.period)\(remaining.rawValue)")
    }

    // MARK: - The worlds

    /// A button over each world, with its number on it. Where they stand
    /// matches `worlds` in OnboardingLight.metal.
    private func worlds(_ placement: LunchPlacement?, metrics: StageMetrics) -> some View {
        ZStack {
            ForEach(Array(UserConfig.lunchPeriods), id: \.self) { period in
                let isChosen = placement?.period == period
                let radius: CGFloat = isChosen ? 0.20 : (placement == nil ? 0.118 : 0.073)
                Button {
                    save(LunchPlacement(period: period), keepingAnswers: true)
                } label: {
                    label(for: period, isChosen: isChosen, portion: placement?.portion, unit: metrics.unit)
                        .frame(width: max(radius * 2 * metrics.unit, 60), height: max(radius * 2 * metrics.unit, 60))
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .position(metrics.point(place(of: period, chosen: placement?.period),
                                        isChosen ? 0.02 : (placement == nil ? 0 : -0.018)))
                .accessibilityLabel("\(PeriodID.ordinal(period)) period, \(times(LunchPlacement(period: period)))")
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
            if let placement {
                Text(times(placement))
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(Self.gold)
                    .contentTransition(.numericText())
                    .position(metrics.point(place(of: placement.period, chosen: placement.period), -0.245))
                    .accessibilityHidden(true)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.12), value: placement)
        .fadesInPlace(on: placement)
    }

    private func place(of period: Int, chosen: Int?) -> CGFloat {
        guard let chosen else { return CGFloat(period - 5) * 0.30 }
        if period == chosen { return CGFloat(period - 5) * 0.186 }
        let aside: CGFloat = switch (period, chosen) {
        case (4, 5): -0.40
        case (6, 5): 0.40
        case (5, 4): 0.20
        case (5, 6): -0.20
        default: CGFloat(period - 5) * 0.355
        }
        // The other two stand further back, so they are drawn nearer the middle.
        return aside * 0.89
    }

    /// One label goes before the other comes, so they never show through each other.
    private static let takesTurns = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.25).delay(0.12)),
        removal: .opacity.animation(.easeOut(duration: 0.12)))

    @ViewBuilder
    private func label(for period: Int, isChosen: Bool, portion: HalfChoice?, unit: CGFloat) -> some View {
        if isChosen, let portion, portion != .full {
            HStack(spacing: unit * 0.075) {
                ForEach([HalfChoice.a, .b], id: \.self) { half in
                    Text("\(period)\(half.rawValue)")
                        .opacity(half == portion ? 1 : 0.55)
                }
            }
            .font(.system(size: unit * 0.10, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 6)
            .transition(Self.takesTurns)
        } else {
            Text(String(period))
                .font(.system(size: unit * (isChosen ? 0.17 : 0.10), weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.6), radius: 6)
                .transition(Self.takesTurns)
        }
    }

    // MARK: - How much of it, and the rest

    /// The whole period or either half, each with the times lunch would run.
    private func portionPicker(_ placement: LunchPlacement) -> some View {
        choices {
            ForEach([HalfChoice.full, .a, .b], id: \.self) { portion in
                let name = portion == .full ? "All of \(PeriodID.ordinal(placement.period))" : "\(placement.period)\(portion.rawValue)"
                choice(name, detail: times(LunchPlacement(period: placement.period, portion: portion)),
                       isSelected: placement.portion == portion) {
                    var updated = placement
                    updated.portion = portion
                    save(updated)
                }
            }
        }
    }

    /// What fills the half lunch leaves. The class next door is offered only
    /// while it is there to run long.
    private func otherHalfPicker(_ placement: LunchPlacement) -> some View {
        var options: [LunchPlacement.OtherHalf] = [.free, .advisory]
        if model.config.neighborClassCanFill(placement) { options.append(.neighborClass) }
        return choices {
            ForEach(options, id: \.self) { option in
                let words = words(for: option, placement: placement)
                choice(words.title, detail: words.detail, isSelected: placement.otherHalf == option) {
                    var updated = placement
                    updated.otherHalf = option
                    save(updated)
                }
            }
        }
    }

    private func choices(@ViewBuilder content: () -> some View) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return layout { content() }
    }

    private func choice(_ title: String, detail: String, isSelected: Bool,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .monospacedDigit()
                    .opacity(0.75)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, 4)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48)
        }
        .buttonStyle(OnboardingChoiceStyle(isSelected: isSelected, tint: Self.gold))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func words(for option: LunchPlacement.OtherHalf,
                       placement: LunchPlacement) -> (title: String, detail: String) {
        switch option {
        case .free: ("Free", "No class")
        case .advisory: ("Advisory", "Freshmen")
        case .neighborClass:
            ("\(PeriodID.ordinal(placement.neighborPeriod ?? placement.period)) period",
             placement.portion == .b ? "Keeps going" : "Starts early")
        }
    }

    /// What the other half holds, in a sentence with its times.
    private func otherHalfSummary(_ placement: LunchPlacement, halfName: String) -> String {
        guard let half = remainingHalfTimes(placement) else { return "" }
        let pref = model.config.timeFormat
        switch placement.otherHalf {
        case .free:
            return "\(halfName) is free, \(TimeDisplay.range(half.start, half.end, pref))."
        case .advisory:
            return "Advisory in \(halfName), \(TimeDisplay.range(half.start, half.end, pref))."
        case .neighborClass:
            let neighbor = PeriodID.ordinal(placement.neighborPeriod ?? placement.period)
            return placement.portion == .b
                ? "\(neighbor) period runs on until \(TimeDisplay.time(half.end, pref, includesMeridiem: false))."
                : "\(neighbor) period starts early, at \(TimeDisplay.time(half.start, pref, includesMeridiem: false))."
        }
    }

    // MARK: - Saving

    /// Moving lunch to another period keeps the answers about its halves. A
    /// half whose neighbour can't run long into it falls back to free.
    private func save(_ new: LunchPlacement, keepingAnswers: Bool = false) {
        var updated = new
        if keepingAnswers, var current = placement {
            current.period = new.period
            updated = current
        }
        // Not taken any earlier: a class still being typed when Back was tapped
        // is saved only once its scene has gone.
        let original = original ?? model.config
        self.original = original
        if updated.otherHalf == .neighborClass, !original.neighborClassCanFill(updated) {
            updated.otherHalf = .free
        }
        guard updated != placement else { return }
        model.updateConfig { config in
            config = original
            if updated != original.lunchPlacement { config.setLunchPlacement(updated) }
        }
        // Lunch has settled its halves anew, so a class freed earlier has no claim on them.
        flow.freedHalves = [:]
        flow.freedLengths = [:]
    }

    // MARK: - Times, on the Standard schedule

    private func times(_ placement: LunchPlacement) -> String {
        day(with: placement).first { $0.role == .lunch }
            .map { TimeDisplay.range($0.start, $0.end, model.config.timeFormat) } ?? ""
    }

    private func remainingHalfTimes(_ placement: LunchPlacement) -> (start: Date, end: Date)? {
        guard let remaining = placement.remainingHalf else { return nil }
        return day(with: LunchPlacement(period: placement.period, portion: placement.portion))
            .first { $0.periodID == .period(placement.period) && $0.half == remaining }
            .map { ($0.start, $0.end) }
    }

    private func day(with placement: LunchPlacement) -> [ResolvedBlock] {
        var config = UserConfig()
        config.setLunchPlacement(placement)
        return standardTemplate(config: config, catalog: model.catalog)
    }
}
