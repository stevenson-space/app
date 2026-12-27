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
    @State private var isAsking = false
    @State private var hasAlert = false
    @State private var rungAt = Date.distantPast

    private var alertsAreOn: Bool { model.prefs.blockEndEnabled || model.prefs.dayBeforeEnabled }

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
            if let sample = SampleClass(in: model) {
                banner(sample.alert, unit: metrics.unit)
                    .scaleEffect(hasAlert || reduceMotion ? 1 : 0.86)
                    .offset(y: hasAlert || reduceMotion ? 0 : -metrics.unit * 0.12)
                    .opacity(hasAlert ? 1 : 0)
                    .position(metrics.point(0, -0.23))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Example alert")
                    .accessibilityValue("\(sample.alert.title). \(sample.alert.body)")
            }
        } words: {
            VStack(spacing: 18) {
                OnboardingWords(headline: "Notifications\nbefore the bell.",
                                detail: "Get a reminder before class ends or when tomorrow’s schedule is different.")
                if !alertsAreOn, !model.notificationAuthDenied {
                    alertChoices
                        .arrives(after: 0.85)
                }
            }
        } actions: {
            Group {
                if alertsAreOn || model.notificationAuthDenied {
                    Button("Continue", action: goOn)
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
                    Button("Not now", action: goOn)
                        .buttonStyle(OnboardingQuietButtonStyle())
                        .disabled(isAsking)
                }
            }
            .arrives(after: 0.5)
        }
        .task { await model.refreshNotificationAuthorization() }
        .task {
            try? await Task.sleep(for: .seconds(1.25))
            guard await flow.canPlay(.alerts) else { return }
            ring()
        }
        .onDisappear { flow.feel.hushBell() }
    }

    private func goOn() { flow.go(to: .everywhere) }

    private func ring() {
        rungAt = .now
        flow.stage.swingBell()
        flow.feel.swingBell()
        guard !hasAlert else { return }
        // Lands as the clapper first meets the bell.
        withAnimation(.spring(duration: 0.55, bounce: 0.3).delay(0.27)) { hasAlert = true }
    }

    // MARK: - Turning them on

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
                    .foregroundStyle(isOn.wrappedValue ? Color(red: 1, green: 0.80, blue: 0.45) : .white.opacity(0.6))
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
            _ = await model.enableNotificationFeatures(features)
            // The student may have gone back, or left, while it was up.
            if flow.scene == .alerts { goOn() }
            isAsking = false
        }
    }

    // MARK: - The alert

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
