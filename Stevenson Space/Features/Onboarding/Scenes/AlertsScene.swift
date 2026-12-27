import ScheduleKit
import SwiftUI

/// The alerts: a bell of light that swings and rings as one drops in, and the
/// one question onboarding asks on the system's behalf.
struct AlertsScene: View {
    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var beforeBell = true
    @State private var nightBefore = true
    /// Whether some were on already when the scene came up. The choices then
    /// show the settings as they are, and change them at once.
    @State private var alertsWereOn = false
    @State private var isAsking = false
    @State private var hasAlert = false
    @State private var rungAt = Date.distantPast

    var body: some View {
        OnboardingPage(height: 0.86) { metrics in
            // Tapping the bell rings it again, once it has come to rest.
            Color.clear
                .contentShape(.circle)
                .frame(width: metrics.unit * 0.46, height: metrics.unit * 0.46)
                .onTapGesture {
                    if Date.now.timeIntervalSince(rungAt) > 3.4 { ring() }
                }
                .position(metrics.point(0, 0.155))
                .accessibilityHidden(true)
            ZStack {
                if let example {
                    // Text has to stay readable when a short screen shrinks the bell.
                    banner(example, unit: min(max(metrics.unit, 330), metrics.size.width))
                        .id(example)
                        .transition(.opacity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Example notification")
                        .accessibilityValue("\(example.title). \(example.body)")
                }
            }
            .animation(.easeInOut(duration: 0.3), value: example)
            .scaleEffect(hasAlert || reduceMotion ? 1 : 0.86)
            .offset(y: hasAlert || reduceMotion ? 0 : -metrics.unit * 0.12)
            .opacity(hasAlert ? 1 : 0)
            .position(metrics.point(0, -0.23))
        } words: {
            VStack(spacing: 18) {
                OnboardingWords(headline: "Notifications\nbefore the bell.",
                                detail: "Get a reminder before class ends or when tomorrow’s schedule is different.")
                if !model.notificationAuthDenied {
                    alertChoices
                        .arrives(after: 0.85)
                }
            }
        } actions: {
            Group {
                if alertsWereOn || model.notificationAuthDenied {
                    Button("Continue") { flow.goOn() }
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                    if model.notificationAuthDenied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        Link("Allow notifications in Settings", destination: url)
                            .buttonStyle(OnboardingQuietButtonStyle())
                    }
                } else {
                    Button("Turn on notifications", action: turnOnAlerts)
                        .buttonStyle(OnboardingPrimaryButtonStyle())
                        .disabled(isAsking || !(beforeBell || nightBefore))
                        .opacity(beforeBell || nightBefore ? 1 : 0.4)
                    Button("Not now") { flow.goOn() }
                        .buttonStyle(OnboardingQuietButtonStyle())
                        .disabled(isAsking)
                }
            }
            .arrives(after: 0.5)
        }
        .onAppear { alertsWereOn = model.prefs.blockEndEnabled || model.prefs.dayBeforeEnabled }
        .task { await model.refreshNotificationAuthorization() }
        .task {
            try? await Task.sleep(for: .seconds(1.25))
            guard await flow.canPlay(.alerts) else { return }
            ring()
        }
        .onDisappear { flow.feel.hushBell() }
    }

    private func ring() {
        rungAt = .now
        flow.stage.swingBell()
        flow.feel.swingBell()
        guard !hasAlert else { return }
        // Lands as the clapper first meets the bell.
        withAnimation(.spring(duration: 0.55, bounce: 0.3).delay(0.27)) { hasAlert = true }
    }

    // MARK: - Turning them on

    /// What there is to be reminded of, each with when it comes: at the times
    /// the student has set, if they have been here before.
    private var alertChoices: some View {
        VStack(spacing: 6) {
            alertButton("Class ending", timing: bellTiming, feature: \.blockEndEnabled, choice: $beforeBell)
            alertButton("Schedule changes", timing: "\(nightTime) the night before", feature: \.dayBeforeEnabled, choice: $nightBefore)
        }
        .padding(.horizontal, 24)
    }

    private var bellTiming: String {
        switch model.prefs.blockEndLeadMinutes {
        case 0: "At the bell"
        case 1: "1 minute before the bell"
        case let minutes: "\(minutes) minutes before the bell"
        }
    }

    private var nightTime: String {
        // On the hour, as it is said: 8 PM.
        model.today.date(at: model.prefs.dayBeforeTime)
            .map { TimeDisplay.time($0, model.config.timeFormat).replacing(":00 ", with: " ") } ?? ""
    }

    /// Whether a kind of notification is picked, or already on.
    private func isOn(_ feature: WritableKeyPath<NotificationPrefs, Bool>, _ choice: Bool) -> Bool {
        alertsWereOn ? model.prefs[keyPath: feature] : choice
    }

    /// Dark whether it is on or off, so that only the button below is filled.
    private func alertButton(_ title: String, timing: String, feature: WritableKeyPath<NotificationPrefs, Bool>,
                             choice: Binding<Bool>) -> some View {
        let isOn = isOn(feature, choice.wrappedValue)
        return Button {
            if alertsWereOn {
                model.setNotificationFeatureEnabled(feature, !isOn)
            } else {
                choice.wrappedValue.toggle()
            }
            flow.feel.tick()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? Color(red: 1, green: 0.80, blue: 0.45) : .white.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(title).fontWeight(.semibold)
                        Spacer(minLength: 0)
                        Text(timing).foregroundStyle(.white.opacity(0.75))
                    }
                    .lineLimit(1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).fontWeight(.semibold)
                        Text(timing).foregroundStyle(.white.opacity(0.75))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .font(.footnote)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(OnboardingChoiceStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func turnOnAlerts() {
        isAsking = true
        Task {
            var features: [WritableKeyPath<NotificationPrefs, Bool>] = []
            if beforeBell { features.append(\.blockEndEnabled) }
            if nightBefore { features.append(\.dayBeforeEnabled) }
            // Whatever the answer to the system's own question, that was the
            // last one here.
            _ = await model.enableNotificationFeatures(features)
            // The student may have gone back, or left, while it was up.
            if flow.scene == .alerts { flow.goOn() }
            isAsking = false
        }
    }

    // MARK: - The alert

    /// One the choices below would send, worded by the real planner: the end of
    /// a class, or a change of schedule if that is all there is to hear about.
    private var example: PlannedNotification? {
        if model.notificationAuthDenied || isOn(\.blockEndEnabled, beforeBell) {
            return SampleClass(in: model)?.alert
        }
        guard isOn(\.dayBeforeEnabled, nightBefore) else { return nil }
        return NotificationPlanner.plan(days: [model.notificationPreviewDay(running: .lateArrival)],
                                        prefs: NotificationPrefs(dayBeforeEnabled: true, dayBeforeTime: model.prefs.dayBeforeTime),
                                        now: .distantPast, timeFormat: model.config.timeFormat).first
    }

    private func banner(_ alert: PlannedNotification, unit: CGFloat) -> some View {
        HStack(spacing: unit * 0.03) {
            RoundedRectangle(cornerRadius: unit * 0.027, style: .continuous)
                .fill(LinearGradient(colors: [StevensonPalette.fieldTop, StevensonPalette.fieldBottom],
                                     startPoint: .top, endPoint: .bottom))
                .overlay {
                    Circle().trim(from: 0, to: 0.62)
                        .stroke(StevensonPalette.gold, style: StrokeStyle(lineWidth: unit * 0.011, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(unit * 0.027)
                }
                .frame(width: unit * 0.11, height: unit * 0.11)
            VStack(alignment: .leading, spacing: unit * 0.004) {
                HStack(alignment: .firstTextBaseline, spacing: unit * 0.02) {
                    Text(alert.title)
                        .font(.system(size: unit * 0.042, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    // Where a real one says how long ago it came.
                    Text("Preview")
                        .font(.system(size: max(unit * 0.034, 11)))
                        .foregroundStyle(.white.opacity(0.7))
                        .fixedSize()
                }
                Text(alert.body)
                    .font(.system(size: unit * 0.039))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
            }
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(.white)
        .padding(unit * 0.034)
        .frame(width: unit * 0.80)
        .background(Color(red: 0.24, green: 0.20, blue: 0.14).opacity(0.88),
                    in: .rect(cornerRadius: unit * 0.066, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: unit * 0.066, style: .continuous)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        }
    }
}
