import ScheduleKit
import SwiftUI

/// The alerts: a bell of light that swings and rings as one drops in, and the
/// one question onboarding asks on the system's behalf.
struct AlertsScene: View {
    /// What there is to be reminded of, as in Settings.
    private enum Kind: CaseIterable {
        case classEnd, nightBefore, morningOf

        var title: String {
            switch self {
            case .classEnd: "Class ending"
            case .nightBefore: "Night before a special day"
            case .morningOf: "Morning of a special day"
            }
        }

        var feature: WritableKeyPath<NotificationPrefs, Bool> {
            switch self {
            case .classEnd: \.blockEndEnabled
            case .nightBefore: \.dayBeforeEnabled
            case .morningOf: \.morningEnabled
            }
        }
    }

    private static let gold = Color(red: 1, green: 0.80, blue: 0.45)

    @Environment(AppModel.self) private var model
    @Environment(OnboardingFlow.self) private var flow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    @State private var picked: Set<Kind> = [.classEnd, .nightBefore]
    /// The one touched last, which is the one to show an example of.
    @State private var shown = Kind.classEnd
    /// Whether some were on already when the scene came up. The choices then
    /// show the settings as they are, and change them at once.
    @State private var alertsWereOn = false
    @State private var isAsking = false
    @State private var hasAlert = false
    @State private var rungAt = Date.distantPast

    var body: some View {
        OnboardingPage(height: 0.86, scrollsFrom: .xLarge) { metrics in
            // Tapping the bell rings it again, once it has come to rest.
            Color.clear
                .contentShape(.circle)
                .frame(width: metrics.unit * 0.46, height: metrics.unit * 0.46)
                .onTapGesture {
                    if Date.now.timeIntervalSince(rungAt) > 3.4 { ring() }
                }
                .position(metrics.point(0, 0.155))
                .accessibilityHidden(true)
            let isUp = hasAlert && hasExample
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
            .scaleEffect(isUp || reduceMotion ? 1 : 0.86)
            .offset(y: isUp || reduceMotion ? 0 : -metrics.unit * 0.12)
            .opacity(isUp ? 1 : 0)
            // Goes back up the way it came once there is none to show.
            .animation(hasExample ? .spring(duration: 0.45, bounce: 0.25) : .smooth(duration: 0.3), value: hasExample)
            .accessibilityHidden(!isUp)
            .position(metrics.point(0, -0.23))
        } words: {
            VStack(spacing: 18) {
                OnboardingWords(headline: "Notifications\nbefore the bell.",
                                detail: "Get a reminder before class ends or when the schedule is different.")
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
                        .disabled(isAsking || picked.isEmpty)
                        .opacity(picked.isEmpty ? 0.4 : 1)
                    Button("Not now") { flow.goOn() }
                        .buttonStyle(OnboardingQuietButtonStyle())
                        .disabled(isAsking)
                }
            }
            .arrives(after: 0.5)
        }
        .onAppear { alertsWereOn = model.prefs.anyEnabled }
        .task { await model.refreshNotificationAuthorization() }
        .task {
            try? await Task.sleep(for: .seconds(1.25))
            guard flow.canPlay(.alerts) else { return }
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

    /// What there is to be reminded of, each with when it comes.
    private var alertChoices: some View {
        VStack(spacing: 6) {
            ForEach(Kind.allCases, id: \.self) { alertRow($0) }
        }
        .padding(.horizontal, 24)
        .onChange(of: model.prefs.blockEndLeadMinutes) { shown = .classEnd }
        .onChange(of: model.prefs.dayBeforeTime) { shown = .nightBefore }
        .onChange(of: model.prefs.morningTime) { shown = .morningOf }
    }

    /// Whether a kind of notification is picked, or already on.
    private func isOn(_ kind: Kind) -> Bool {
        alertsWereOn ? model.prefs[keyPath: kind.feature] : picked.contains(kind)
    }

    private func toggle(_ kind: Kind) {
        let turnsOn = !isOn(kind)
        // The last one to go is still the example while that leaves.
        if turnsOn || Kind.allCases.filter(isOn) == [kind] { shown = kind }
        if alertsWereOn {
            model.setNotificationFeatureEnabled(kind.feature, turnsOn)
        } else if turnsOn {
            picked.insert(kind)
        } else {
            picked.remove(kind)
        }
        flow.feel.tick()
    }

    /// Dark whether it is on or off, so that only the button below is filled.
    private func alertRow(_ kind: Kind) -> some View {
        let isOn = isOn(kind)
        return ViewThatFits(in: .horizontal) {
            // Smaller before it takes a second line.
            ForEach([Font.subheadline, .footnote], id: \.self) { font in
                HStack(spacing: 8) {
                    alertButton(kind, isOn: isOn, font: font).lineLimit(1)
                    timing(of: kind, isOn: isOn)
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                alertButton(kind, isOn: isOn)
                timing(of: kind, isOn: isOn)
                    .padding(.leading, 28)
                    .padding(.bottom, 8)
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .background(.white.opacity(0.13), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay {
            if contrast == .increased {
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.7))
            }
        }
        // VoiceOver doesn’t say what a time is for, so each is kept with its row’s name.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind.title)
    }

    private func alertButton(_ kind: Kind, isOn: Bool, font: Font = .subheadline) -> some View {
        Button { toggle(kind) } label: {
            HStack(spacing: 8) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? Self.gold : .white.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                Text(kind.title)
                    .fontWeight(.medium)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
            }
            .font(font)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// When it comes, to change once it is on.
    private func timing(of kind: Kind, isOn: Bool) -> some View {
        Group {
            switch kind {
            case .classEnd: leadMenu
            case .nightBefore: AlertTimePicker(time: model.alertTime(\.dayBeforeTime))
            case .morningOf: AlertTimePicker(time: model.alertTime(\.morningTime))
            }
        }
        .tint(Self.gold)
        .disabled(!isOn)
        // A menu dims by itself, a time doesn’t.
        .opacity(isOn || kind == .classEnd ? 1 : 0.4)
        .animation(.easeOut(duration: 0.2), value: isOn)
    }

    private var leadMenu: some View {
        Picker("How early", selection: model.blockEndLead) {
            ForEach(NotificationSettingsView.leadMinutes, id: \.self) { minutes in
                Text(NotificationSettingsView.leadLabel(minutes)).tag(minutes)
            }
        }
        .pickerStyle(.menu)
        .tint(.white)
    }

    private func turnOnAlerts() {
        isAsking = true
        Task {
            // Whatever the answer to the system's own question, that was the
            // last one here.
            _ = await model.enableNotificationFeatures(picked.map(\.feature))
            // The student may have gone back, or left, while it was up.
            if flow.scene == .alerts { flow.goOn() }
            isAsking = false
        }
    }

    // MARK: - The alert

    /// Whether the choices below would send any.
    private var hasExample: Bool {
        model.notificationAuthDenied || Kind.allCases.contains(where: isOn)
    }

    /// One the choices below would send, worded by the real planner. With none
    /// picked it stays as it was, out of sight.
    private var example: PlannedNotification? {
        let kind = model.notificationAuthDenied ? .classEnd : isOn(shown) ? shown : Kind.allCases.first(where: isOn) ?? shown
        guard kind != .classEnd else { return SampleClass(in: model)?.alert }
        var prefs = NotificationPrefs()
        prefs[keyPath: kind.feature] = true
        return NotificationPlanner.plan(days: [model.notificationPreviewDay(running: .lateArrival)],
                                        prefs: prefs, now: .distantPast, timeFormat: model.config.timeFormat).first
    }

    private func banner(_ alert: PlannedNotification, unit: CGFloat) -> some View {
        HStack(spacing: unit * 0.03) {
            // The file Xcode makes from the app's icon, so it is always the real one.
            if let icon = UIImage(named: "AppIcon60x60") {
                Image(uiImage: icon)
                    .resizable()
                    .frame(width: unit * 0.11, height: unit * 0.11)
                    .clipShape(.rect(cornerRadius: unit * 0.025, style: .continuous))
            }
            VStack(alignment: .leading, spacing: unit * 0.004) {
                Text(alert.title)
                    .font(.system(size: unit * 0.042, weight: .semibold))
                    .lineLimit(1)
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
