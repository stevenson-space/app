import ScheduleKit
import SwiftUI

/// The app without opening it: a Lock Screen drawn in light, counting down one
/// of the student's own classes, as the alert before its bell drops in.
struct GlanceScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let finish: () -> Void

    @State private var beforeBell = true
    @State private var nightBefore = true
    @State private var isAsking = false
    @State private var hasAlert = false
    @State private var arrival = Date.now

    private var alertsAreOn: Bool { model.prefs.blockEndEnabled || model.prefs.dayBeforeEnabled }

    var body: some View {
        OnboardingPage(height: 0.86) { metrics in
            if let sample {
                lockScreen(sample, metrics: metrics)
                    .arrives(after: 0.6)
            }
        } words: {
            VStack(spacing: 18) {
                OnboardingWords(headline: "One glance,\nand you know.",
                                detail: "Hold your Lock Screen to add the widget,\nor let an alert find you first.")
                if !alertsAreOn, !model.notificationAuthDenied {
                    alertChoices
                        .arrives(after: 0.85)
                }
            }
        } actions: {
            Group {
                if alertsAreOn || model.notificationAuthDenied {
                    Button("Finish", action: finish)
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                    if model.notificationAuthDenied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        Link("Allow alerts in Settings", destination: url)
                            .buttonStyle(OnboardingQuietButtonStyle())
                    }
                } else {
                    Button("Turn on alerts", action: turnOnAlerts)
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                        .disabled(isAsking || !(beforeBell || nightBefore))
                        .opacity(beforeBell || nightBefore ? 1 : 0.4)
                    Button("Not now", action: finish)
                        .buttonStyle(OnboardingQuietButtonStyle())
                        .disabled(isAsking)
                }
            }
            .arrives(after: 0.5)
        }
        .task { await model.refreshNotificationAuthorization() }
        .task {
            try? await Task.sleep(for: .seconds(reduceMotion ? 0.4 : 1.9))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.3) : .spring(duration: 0.55, bounce: 0.25)) { hasAlert = true }
            flow.stage.alert()
            flow.feel.snap()
        }
    }

    // MARK: - Alerts

    private var alertChoices: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { alertButtons }
            VStack(spacing: 8) { alertButtons }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder private var alertButtons: some View {
        alertButton("Before each bell", isOn: $beforeBell)
        alertButton("Before special days", isOn: $nightBefore)
    }

    /// Dark whether it is on or off, so that only the button below is filled.
    private func alertButton(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
            flow.feel.tick()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isOn.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn.wrappedValue ? Color(red: 0.55, green: 0.80, blue: 1) : .white.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                Text(title)
            }
            .font(.footnote.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 13)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
        }
        .buttonStyle(OnboardingChoiceStyle())
        .accessibilityAddTraits(isOn.wrappedValue ? .isSelected : [])
    }

    private func turnOnAlerts() {
        isAsking = true
        Task {
            var features: [WritableKeyPath<NotificationPrefs, Bool>] = []
            if beforeBell { features.append(\.blockEndEnabled) }
            if nightBefore { features.append(\.dayBeforeEnabled) }
            // Whatever the answer to the system's own question, that was the
            // last one here.
            if await model.enableNotificationFeatures(features) { flow.feel.snap() }
            finish()
        }
    }

    // MARK: - The sample

    private struct Sample {
        var block: ResolvedSpan
        var alert: PlannedNotification
        var alertTime: Date
    }

    /// The first named class of the day, or the second period, with the alert
    /// the app would send before it ends.
    private var sample: Sample? {
        let day = model.notificationPreviewDay(running: .standard)
        let named = Set(model.config.customizations.compactMap { $0.value.name?.nilIfBlank })
        let classes = day.moments.dropLast().filter { $0.role == .classPeriod }
        guard let block = classes.first(where: { named.contains($0.displayName) }) ?? classes.dropFirst().first else { return nil }
        let prefs = NotificationPrefs(blockEndEnabled: true, blockEndLeadMinutes: model.prefs.blockEndLeadMinutes)
        let alerts = NotificationPlanner.plan(days: [day], prefs: prefs, now: .distantPast, timeFormat: model.config.timeFormat)
        for alert in alerts where alert.identifier.hasPrefix("end.") {
            if let time = alert.fireDate(), time >= block.start, time <= block.end {
                return Sample(block: block, alert: alert, alertTime: time)
            }
        }
        return nil
    }

    private func lockScreen(_ sample: Sample, metrics: StageMetrics) -> some View {
        let unit = metrics.unit
        let lead = sample.block.end.timeIntervalSince(sample.alertTime)
        return ZStack {
            VStack(spacing: -unit * 0.01) {
                Text(TimeDisplay.shortDayLabel(model.nextSchoolDay?.day ?? model.today))
                    .font(.system(size: unit * 0.042, weight: .semibold))
                    .foregroundStyle(Color(red: 0.87, green: 0.92, blue: 1))
                Text(TimeDisplay.time(sample.alertTime, model.config.timeFormat, includesMeridiem: false))
                    .font(.system(size: unit * 0.19, weight: .medium, design: .rounded))
                    .monospacedDigit()
            }
            .position(metrics.point(0, 0.222))

            // Worded and ordered as the Lock Screen widget is.
            TimelineView(.periodic(from: arrival, by: 1)) { context in
                let remaining = max(lead - context.date.timeIntervalSince(arrival), 0)
                VStack(alignment: .leading, spacing: unit * 0.008) {
                    Text("Period ends in")
                        .font(.system(size: unit * 0.035, weight: .semibold))
                        .foregroundStyle(Color(red: 0.74, green: 0.82, blue: 1))
                    Text(TimeDisplay.countdown(remaining))
                        .font(.system(size: unit * 0.08, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(reduceMotion ? nil : .snappy, value: context.date)
                    Text(sample.block.displayName)
                        .font(.system(size: unit * 0.038, weight: .semibold))
                }
                .lineLimit(1)
                .frame(width: unit * 0.46, alignment: .leading)
            }
            .position(metrics.point(0, -0.006))

            banner(sample.alert, unit: unit)
                .scaleEffect(hasAlert || reduceMotion ? 1 : 0.86)
                .offset(y: hasAlert || reduceMotion ? 0 : -unit * 0.10)
                .opacity(hasAlert ? 1 : 0)
                .position(metrics.point(0, -0.205))
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example Lock Screen")
        .accessibilityValue("\(sample.block.displayName) ends in \(TimeDisplay.spokenDuration(lead)). Alert: \(sample.alert.title). \(sample.alert.body)")
    }

    private func banner(_ alert: PlannedNotification, unit: CGFloat) -> some View {
        HStack(spacing: unit * 0.024) {
            RoundedRectangle(cornerRadius: unit * 0.021, style: .continuous)
                .fill(LinearGradient(colors: [StevensonPalette.fieldTop, StevensonPalette.fieldBottom],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    Circle().trim(from: 0, to: 0.62)
                        .stroke(StevensonPalette.gold, style: StrokeStyle(lineWidth: unit * 0.0085, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(unit * 0.021)
                }
                .frame(width: unit * 0.085, height: unit * 0.085)
            VStack(alignment: .leading, spacing: unit * 0.003) {
                Text(alert.title)
                    .font(.system(size: unit * 0.034, weight: .semibold))
                    .lineLimit(1)
                Text(alert.body)
                    .font(.system(size: unit * 0.032))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
            }
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(unit * 0.026)
        .frame(width: unit * 0.53)
        .background(Color(red: 0.17, green: 0.21, blue: 0.32).opacity(0.85),
                    in: .rect(cornerRadius: unit * 0.052, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: unit * 0.052, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 1)
        }
    }
}
