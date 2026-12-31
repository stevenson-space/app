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
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    @State private var screen = Screen.home
    /// How many of the screen's widgets have landed.
    @State private var landed = 0
    @State private var isTouched = false
    /// How wide the words of the Lock Screen's countdown are, in stage units.
    @State private var countdownWidth = 0.32
    /// When the countdowns began.
    @State private var start = Date.now

    var body: some View {
        OnboardingPage(height: 0.86) { metrics in
            if let sample = SampleClass(in: model) {
                let lunch = model.lunchMenu(for: model.preferredLunchDay(startingAt: model.today))?.sections.first
                TimelineView(.periodic(from: start, by: 1)) { context in
                    let remaining = max(sample.remaining - context.date.timeIntervalSince(start), 0)
                    ZStack {
                        switch screen {
                        case .home: homeScreen(sample, lunch: lunch, remaining: remaining, metrics: metrics).transition(.opacity)
                        case .lock: lockScreen(sample, remaining: remaining, metrics: metrics).transition(.opacity)
                        }
                    }
                    .foregroundStyle(.white)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Example \(screen.rawValue)")
                    .accessibilityValue(description(sample, remaining: remaining))
                }
            }
        } words: {
            VStack(spacing: 18) {
                PhoneScreenPicker(selection: screen) { option in
                    isTouched = true
                    guard screen != option else { return }
                    flow.feel.tick()
                    show(option)
                }
                .arrives(after: 0.65)
                OnboardingWords(headline: "Your day,\nat a glance.",
                                detail: "Widgets for your Home and Lock Screens.\nNo need to open the app.")
            }
        } actions: {
            Button("Continue") { flow.goOn() }
                .buttonStyle(OnboardingPrimaryButtonStyle())
                .arrives(after: 0.5)
        }
        .task(id: screen) { await drop() }
    }

    // MARK: - Showing where they go

    private func show(_ next: Screen) {
        landed = 0
        withAnimation(.easeInOut(duration: 0.35)) { screen = next }
    }

    /// Lands the screen's widgets, then goes on from the Home Screen to the Lock
    /// Screen by itself, unless a finger has taken over.
    private func drop() async {
        guard !voiceOver else { return landed = 2 }
        for index in 0..<2 {
            // The first waits for the phone to form.
            let wait = index > 0 ? 0.42 : screen == .home && !isTouched ? 1.15 : 0.5
            try? await Task.sleep(for: .seconds(wait))
            guard flow.canPlay(.widgets) else { return }
            withAnimation(.spring(duration: 0.5, bounce: 0.3)) { landed = index + 1 }
            try? await Task.sleep(for: .seconds(0.14))
            guard flow.canPlay(.widgets) else { return }
            let spot = middle(of: index)
            flow.stage.pulse(from: spot.x, spot.y)
            flow.feel.arrive(note: (screen == .home ? 0 : 2) + index)
        }
        guard screen == .home, !isTouched else { return }
        try? await Task.sleep(for: .seconds(2.6))
        guard flow.canPlay(.widgets), !isTouched else { return }
        show(.lock)
    }

    /// The middle of one of the screen's widgets, in stage units.
    private func middle(of index: Int) -> (x: Float, y: Float) {
        switch screen {
        case .home: (index == 0 ? -0.135 : 0.135, 0.20)
        // The first has no edges to see, so its middle is that of its words,
        // which start at the left of the room it has.
        case .lock: (index == 0 ? Float(-0.25 + countdownWidth / 2) : 0.185, -0.02)
        }
    }

    // MARK: - The Home Screen

    private func homeScreen(_ sample: SampleClass, lunch: LunchMenuSection?, remaining: TimeInterval,
                            metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return ZStack {
            PhoneApps(metrics: metrics)
            countdownWidget(sample, remaining: remaining, unit: unit)
                .modifier(Landing(hasLanded: landed > 0, height: unit * 0.2))
                .position(metrics.point(-0.135, 0.20))
            lunchWidget(lunch, unit: unit)
                .modifier(Landing(hasLanded: landed > 1, height: unit * 0.2))
                .position(metrics.point(0.135, 0.20))
        }
    }

    /// Laid out and worded as the small School Schedule widget is.
    private func countdownWidget(_ sample: SampleClass, remaining: TimeInterval, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.006) {
            Text("Period ends in")
                .font(.system(size: unit * 0.0205, weight: .semibold))
                .foregroundStyle(ScheduleStyle.tint(for: .classPeriod))
            countdown(remaining)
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
    private func lunchWidget(_ section: LunchMenuSection?, unit: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: unit * 0.014) {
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

    private func lockScreen(_ sample: SampleClass, remaining: TimeInterval, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        return ZStack {
            PhoneClock(time: sample.time, metrics: metrics)

            VStack(alignment: .leading, spacing: 0) {
                Text("Period ends in")
                    .font(.system(size: unit * 0.027))
                    .foregroundStyle(Color(red: 0.74, green: 0.82, blue: 1))
                countdown(remaining)
                    .font(.system(size: unit * 0.058, weight: .bold))
                Text(sample.block.displayName)
                    .font(.system(size: unit * 0.030, weight: .semibold))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .onGeometryChange(for: Double.self) { $0.size.width / unit } action: { countdownWidth = $0 }
            .frame(width: unit * 0.32, alignment: .leading)
            .modifier(Landing(hasLanded: landed > 0, height: unit * 0.16))
            .position(metrics.point(-0.09, -0.02))

            VStack(spacing: 0) {
                Text("ENDS IN")
                    .font(.system(size: unit * 0.020, weight: .semibold))
                countdown(remaining)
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

    private func countdown(_ remaining: TimeInterval) -> some View {
        Text(TimeDisplay.countdown(remaining))
            .monospacedDigit()
            .contentTransition(.numericText(countsDown: true))
            .animation(.snappy, value: remaining)
    }

    private func description(_ sample: SampleClass, remaining: TimeInterval) -> String {
        let name = sample.block.displayName
        let schedule = remaining < 1 ? "\(name) has ended" : "\(name) ends in \(TimeDisplay.spokenDuration(remaining))"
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
