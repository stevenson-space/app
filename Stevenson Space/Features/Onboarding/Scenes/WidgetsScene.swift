import ScheduleKit
import SwiftUI

/// The widgets, on a phone drawn in light: they drop onto its Home Screen one
/// at a time, then it turns into the Lock Screen and they drop there too.
struct WidgetsScene: View {
    private enum Screen: String, CaseIterable {
        case home = "Home Screen", lock = "Lock Screen"
    }

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var screen = Screen.home
    /// How many of the screen's widgets have landed.
    @State private var landed = 0
    @State private var isTouched = false
    /// When the countdowns began.
    @State private var start = Date.now

    var body: some View {
        OnboardingPage(height: 0.86) { metrics in
            if let sample = SampleClass(in: model) {
                ZStack {
                    switch screen {
                    case .home: homeScreen(sample, metrics: metrics).transition(.opacity)
                    case .lock: lockScreen(sample, metrics: metrics).transition(.opacity)
                    }
                }
                .foregroundStyle(.white)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Example \(screen.rawValue)")
                .accessibilityValue(description(sample))
            }
        } words: {
            VStack(spacing: 18) {
                screens
                    .arrives(after: 0.65)
                OnboardingWords(headline: "Your day,\nat a glance.",
                                detail: "Widgets for your Home and Lock Screens.\nTouch and hold either one to add them.")
            }
        } actions: {
            Button("Continue") { flow.go(to: .controls) }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .task(id: screen) { await drop() }
    }

    // MARK: - Which screen

    private var screens: some View {
        HStack(spacing: 6) {
            ForEach(Screen.allCases, id: \.self) { option in
                Button {
                    isTouched = true
                    guard screen != option else { return }
                    flow.feel.tick()
                    show(option)
                } label: {
                    Text(option.rawValue)
                        .font(.footnote.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                }
                .buttonStyle(OnboardingChoiceStyle(isSelected: screen == option))
                .accessibilityAddTraits(screen == option ? .isSelected : [])
            }
        }
        .padding(.horizontal, 12)
    }

    private func show(_ next: Screen) {
        landed = 0
        withAnimation(.easeInOut(duration: 0.35)) { screen = next }
    }

    /// Lands the screen's widgets, then goes on from the Home Screen to the Lock
    /// Screen by itself, unless a finger has taken over.
    private func drop() async {
        guard !reduceMotion, !voiceOver else { return landed = 2 }
        let spots: [(x: Float, y: Float)] = screen == .home ? [(-0.135, 0.20), (0.135, 0.20)] : [(-0.08, -0.02), (0.19, -0.02)]
        for (index, spot) in spots.enumerated() {
            // The first waits for the phone to form.
            let wait = index > 0 ? 0.42 : screen == .home && !isTouched ? 1.15 : 0.5
            try? await Task.sleep(for: .seconds(wait))
            guard await flow.canPlay(.widgets) else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.3)) { landed = index + 1 }
            try? await Task.sleep(for: .seconds(0.14))
            guard await flow.canPlay(.widgets) else { return }
            flow.stage.pulse(from: spot.x, spot.y)
            flow.feel.arrive(note: (screen == .home ? 0 : 2) + index)
        }
        guard screen == .home, !isTouched else { return }
        try? await Task.sleep(for: .seconds(2.6))
        guard await flow.canPlay(.widgets), !isTouched else { return }
        show(.lock)
    }

    // MARK: - The Home Screen

    private func homeScreen(_ sample: SampleClass, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return ZStack {
            // The student's other apps.
            ForEach(0..<8) { index in
                RoundedRectangle(cornerRadius: unit * 0.024, style: .continuous)
                    .fill(.white.opacity(index < 4 ? 0.13 : 0.07))
                    .frame(width: unit * 0.098, height: unit * 0.098)
                    .position(metrics.point(-0.2085 + 0.139 * CGFloat(index % 4), index < 4 ? -0.005 : -0.150))
            }
            countdownWidget(sample, unit: unit)
                .modifier(Landing(hasLanded: landed > 0, height: unit * 0.2))
                .position(metrics.point(-0.135, 0.20))
            lunchWidget(unit: unit)
                .modifier(Landing(hasLanded: landed > 1, height: unit * 0.2))
                .position(metrics.point(0.135, 0.20))
        }
    }

    /// Laid out and worded as the small School Schedule widget is.
    private func countdownWidget(_ sample: SampleClass, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.006) {
            Text("Period ends in")
                .font(.system(size: unit * 0.0205, weight: .semibold))
                .foregroundStyle(ScheduleStyle.tint(for: .classPeriod))
            countdown(sample)
                .font(.system(size: unit * 0.068, weight: .bold, design: .rounded))
            Text("\(ScheduleStyle.emoji(for: sample.block, config: model.config)) \(sample.block.displayName)")
                .font(.system(size: unit * 0.027, weight: .semibold))
                .lineLimit(2)
            Text(TimeDisplay.range(sample.block.start, sample.block.end, model.config.timeFormat))
                .font(.system(size: unit * 0.0185))
                .foregroundStyle(.white.opacity(0.6))
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .modifier(WidgetCard(unit: unit, alignment: .leading))
    }

    /// Laid out and worded as the small Lunch Menu widget is.
    private func lunchWidget(unit: CGFloat) -> some View {
        let section = model.lunchMenu(for: model.preferredLunchDay(startingAt: model.today))?.sections.first
        return VStack(alignment: .leading, spacing: unit * 0.014) {
            Label("LUNCH", systemImage: "fork.knife")
                .font(.system(size: unit * 0.0185, weight: .bold))
                .tracking(1)
                .foregroundStyle(ScheduleStyle.tint(for: .classPeriod))
            if let section, let item = section.items.first {
                Label(section.station.title, systemImage: section.station.icon)
                    .font(.system(size: unit * 0.021, weight: .semibold))
                    .foregroundStyle(section.station.color)
                Text(item)
                    .font(.system(size: unit * 0.027, weight: .semibold))
                    .lineLimit(3)
            } else {
                Text("See what’s for lunch each school day.")
                    .font(.system(size: unit * 0.027, weight: .semibold))
                    .lineLimit(4)
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .modifier(WidgetCard(unit: unit, alignment: .topLeading))
    }

    // MARK: - The Lock Screen

    private func lockScreen(_ sample: SampleClass, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return ZStack {
            VStack(spacing: -unit * 0.01) {
                Text(TimeDisplay.shortDayLabel(model.nextSchoolDay?.day ?? model.today))
                    .font(.system(size: unit * 0.042, weight: .semibold))
                    .foregroundStyle(Color(red: 0.87, green: 0.92, blue: 1))
                Text(TimeDisplay.time(sample.time, model.config.timeFormat, includesMeridiem: false))
                    .font(.system(size: unit * 0.19, weight: .medium, design: .rounded))
                    .monospacedDigit()
            }
            .position(metrics.point(0, 0.205))

            VStack(alignment: .leading, spacing: 0) {
                Text("Period ends in")
                    .font(.system(size: unit * 0.027))
                    .foregroundStyle(Color(red: 0.74, green: 0.82, blue: 1))
                countdown(sample)
                    .font(.system(size: unit * 0.058, weight: .bold))
                Text(sample.block.displayName)
                    .font(.system(size: unit * 0.030, weight: .semibold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: unit * 0.32, alignment: .leading)
            .modifier(Landing(hasLanded: landed > 0, height: unit * 0.16))
            .position(metrics.point(-0.09, -0.02))

            VStack(spacing: 0) {
                Text("ENDS IN")
                    .font(.system(size: unit * 0.020, weight: .semibold))
                countdown(sample)
                    .font(.system(size: unit * 0.040, weight: .semibold, design: .rounded))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, unit * 0.012)
            .frame(width: unit * 0.145, height: unit * 0.145)
            .background(.white.opacity(0.17), in: .circle)
            .modifier(Landing(hasLanded: landed > 1, height: unit * 0.16))
            .position(metrics.point(0.185, -0.02))
        }
    }

    // MARK: - What they say

    private func countdown(_ sample: SampleClass) -> some View {
        TimelineView(.periodic(from: start, by: 1)) { context in
            Text(TimeDisplay.countdown(max(sample.remaining - context.date.timeIntervalSince(start), 0)))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
                .animation(reduceMotion ? nil : .snappy, value: context.date)
        }
    }

    private func description(_ sample: SampleClass) -> String {
        let schedule = "\(sample.block.displayName) ends in \(TimeDisplay.spokenDuration(sample.remaining))"
        return switch screen {
        case .home: "Two widgets. School Schedule: \(schedule). Lunch Menu: what’s for lunch."
        case .lock: "Two widgets under the clock. \(schedule)."
        }
    }
}

/// The dark rounded square of a small widget.
private struct WidgetCard: ViewModifier {
    let unit: CGFloat
    let alignment: Alignment

    func body(content: Content) -> some View {
        content
            .padding(unit * 0.024)
            .frame(width: unit * 0.25, height: unit * 0.25, alignment: alignment)
            .background(Color(white: 0.11).opacity(0.94), in: .rect(cornerRadius: unit * 0.052, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: unit * 0.052, style: .continuous)
                    .strokeBorder(.white.opacity(0.13), lineWidth: 1)
            }
    }
}

/// Drops something in from above the page, close to the eye, onto its place.
private struct Landing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let hasLanded: Bool
    let height: CGFloat

    func body(content: Content) -> some View {
        content
            .scaleEffect(hasLanded || reduceMotion ? 1 : 1.5)
            .offset(y: hasLanded || reduceMotion ? 0 : -height)
            .blur(radius: hasLanded || reduceMotion ? 0 : 6)
            .opacity(hasLanded ? 1 : 0)
    }
}
