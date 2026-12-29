import SwiftUI
import ScheduleKit
import UserJot

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(Self.skipNoticeKey) private var skipFeedbackPrivacyNotice = false
    @State private var showingFeedback = false
    @State private var showingFeedbackPrivacyNotice = false
    @State private var openFeedbackAfterNotice = false

    private static let skipNoticeKey = "skipFeedbackPrivacyNotice"

    #if DEBUG
    static func resetPrivacyNoticeIfRequested() {
        if ProcessInfo.processInfo.arguments.contains("--reset-feedback-privacy-notice") {
            UserDefaults.standard.removeObject(forKey: skipNoticeKey)
        }
    }
    #endif

    var body: some View {
        NavigationStack {
            Form {
                myScheduleSection
                notificationsSection
                overrideSection
                appearanceSection
                feedbackSection
                aboutSection
                #if DEBUG
                DeveloperSection()
                #endif
            }
            .navigationTitle("Settings")
        }
        .sheet(isPresented: $showingFeedback) {
            FeedbackSheet()
        }
    }

    // MARK: - My schedule

    private var myScheduleSection: some View {
        Section {
            NavigationLink {
                PeriodEditorListView()
            } label: {
                Label("My Schedule", systemImage: "scroll")
            }
        } header: {
            Text("My Schedule")
        }
    }

    // MARK: - Notifications

    private var notificationsSection: some View {
        Section {
            NavigationLink {
                NotificationSettingsView()
            } label: {
                Label("Notifications", systemImage: "bell")
            }
        } header: {
            Text("Alerts")
        }
    }

    // MARK: - Override

    private var overrideSection: some View {
        Section {
            NavigationLink {
                OverrideEditorView()
            } label: {
                Label("Set a Day's Schedule", systemImage: "calendar.badge.exclamationmark")
            }
            ForEach(model.overrides, id: \.day) { override in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TimeDisplay.shortDayLabel(override.day))
                            .font(.subheadline.weight(.medium))
                        Text(override.type.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        model.removeOverride(day: override.day)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                }
            }
        } header: {
            Text("Schedule Override")
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Color scheme", selection: Binding(
                get: { model.config.appearance },
                set: { newValue in model.updateConfig { $0.appearance = newValue } })) {
                ForEach(AppearancePref.allCases, id: \.self) { pref in
                    Text(pref.displayName).tag(pref)
                }
            }

            Picker("Time format", selection: Binding(
                get: { model.config.timeFormat },
                set: { newValue in model.updateConfig { $0.timeFormat = newValue } })) {
                ForEach(TimeFormatPref.allCases, id: \.self) { pref in
                    Text(pref.displayName).tag(pref)
                }
            }
        }
    }

    // MARK: - Feedback

    // Setup fetches the board address. Run it once, only when the board opens.
    private static let configureFeedback: Void = UserJot.setup(projectId: "cmxz2e0e7003h0ko7zr3p8krt")

    private func openFeedback() {
        _ = Self.configureFeedback
        showingFeedback = true
    }

    private var feedbackSection: some View {
        Section {
            Button("Questions & Feedback", systemImage: "bubble.left.and.bubble.right") {
                if skipFeedbackPrivacyNotice {
                    openFeedback()
                } else {
                    showingFeedbackPrivacyNotice = true
                }
            }
            .popover(isPresented: $showingFeedbackPrivacyNotice) {
                FeedbackPrivacyPopover { skipNotice in
                    skipFeedbackPrivacyNotice = skipNotice
                    openFeedbackAfterNotice = true
                    showingFeedbackPrivacyNotice = false
                }
                .presentationCompactAdaptation(.popover)
                .onDisappear {
                    if openFeedbackAfterNotice {
                        openFeedbackAfterNotice = false
                        openFeedback()
                    }
                }
            }
        }
    }

    // MARK: - About

    private var aboutSection: some View {
        Section {
            aboutLink("Support", systemImage: "questionmark.circle",
                      destination: URL(string: "https://stevenson.space/app/support")!)
            aboutLink("Privacy Policy", systemImage: "hand.raised",
                      destination: URL(string: "https://stevenson.space/app/privacy")!)
        } header: {
            Text("About")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let appVersion {
                    Text("Version \(appVersion)")
                }
                Text("Stevenson Space is an independent app. It is not affiliated with or endorsed by Adlai E. Stevenson High School.")
                    .font(.caption2)
            }
        }
    }

    /// "1.0.0 (3)": the marketing version plus the build number, so builds
    /// uploaded under the same version can be told apart.
    private var appVersion: String? {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String else { return nil }
        guard let build = info?["CFBundleVersion"] as? String else { return version }
        return "\(version) (\(build))"
    }

    private func aboutLink(_ title: LocalizedStringKey, systemImage: String, destination: URL) -> some View {
        Link(destination: destination) {
            HStack {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: systemImage)
                        .foregroundStyle(.tint)
                }
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            // A concrete color: inside a Link, hierarchical styles like
            // `.primary` resolve against the tint and render the title blue.
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .accessibilityHint("Opens in your browser")
    }
}

private struct FeedbackPrivacyPopover: View {
    @Environment(\.dismiss) private var dismiss
    @State private var skipNotice = false

    let onContinue: (Bool) -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(idealWidth: 310)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Keep personal information private")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text("Posts and comments are public. Leave out your student ID, class schedule, and other personal information, including in screenshots.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Don’t Show Again", isOn: $skipNotice)
                .font(.subheadline)
            ViewThatFits(in: .horizontal) {
                HStack {
                    cancelButton()
                    Spacer()
                    continueButton()
                }
                VStack(spacing: 10) {
                    continueButton(fullWidth: true)
                    cancelButton(fullWidth: true)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .controlSize(.large)
        }
        .padding(20)
    }

    private func cancelButton(fullWidth: Bool = false) -> some View {
        Button(role: .cancel) { dismiss() } label: {
            Text("Cancel").frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(.bordered)
        .keyboardShortcut(.cancelAction)
    }

    private func continueButton(fullWidth: Bool = false) -> some View {
        Button { onContinue(skipNotice) } label: {
            Text("Continue").frame(maxWidth: fullWidth ? .infinity : nil)
        }
        .buttonStyle(.borderedProminent)
        .keyboardShortcut(.defaultAction)
    }
}

private struct FeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            UserJotFeedbackView()
                .navigationTitle("Questions & Feedback")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { dismiss() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: URL(string: "https://shs-space-ios.userjot.com/feedback")!) {
                            Label("Open in Browser", systemImage: "safari")
                        }
                    }
                }
        }
    }
}

#if DEBUG
/// Time travel: shifts the app's clock so every Home state can be exercised
/// on demand. DEBUG builds only; a banner shows whenever it's active.
struct DeveloperSection: View {
    @Environment(SceneNavigation.self) private var navigation
    @Environment(AppModel.self) private var model
    @State private var target = Date()

    private struct Scenario {
        let label: String
        let day: DayKey
        let time: HourMinute
        var override: OverrideType?
    }

    private static let scenarios: [Scenario] = [
        Scenario(label: "Standard · mid class",
                 day: DayKey(year: 2026, month: 9, day: 14), time: HourMinute(hour: 10, minute: 30)),
        Scenario(label: "Standard · passing",
                 day: DayKey(year: 2026, month: 9, day: 14), time: HourMinute(hour: 9, minute: 23)),
        Scenario(label: "Standard · before school",
                 day: DayKey(year: 2026, month: 9, day: 14), time: HourMinute(hour: 7, minute: 50)),
        Scenario(label: "Standard · after school",
                 day: DayKey(year: 2026, month: 9, day: 14), time: HourMinute(hour: 16, minute: 0)),
        Scenario(label: "Late Arrival (override)",
                 day: DayKey(year: 2026, month: 9, day: 15), time: HourMinute(hour: 9, minute: 30),
                 override: .bell(family: .lateArrival)),
        Scenario(label: "PM Assembly (override)",
                 day: DayKey(year: 2026, month: 9, day: 16), time: HourMinute(hour: 14, minute: 50),
                 override: .bell(family: .pmAssembly)),
        Scenario(label: "Async day (override)",
                 day: DayKey(year: 2026, month: 9, day: 17), time: HourMinute(hour: 10, minute: 0),
                 override: .asynchronous),
        Scenario(label: "Weekend",
                 day: DayKey(year: 2026, month: 9, day: 19), time: HourMinute(hour: 12, minute: 0)),
        Scenario(label: "Winter Break",
                 day: DayKey(year: 2026, month: 12, day: 23), time: HourMinute(hour: 12, minute: 0)),
        Scenario(label: "Summer",
                 day: DayKey(year: 2027, month: 6, day: 15), time: HourMinute(hour: 12, minute: 0)),
    ]

    var body: some View {
        Section("Developer — Time Travel") {
            DatePicker("Jump to", selection: $target)
            Button("Jump") {
                model.timeTravelOffset = target.timeIntervalSince(Date())
            }
            Button("Back to real time") {
                model.timeTravelOffset = 0
            }
            .disabled(!model.isTimeTraveling)
            LabeledContent("App & widget clock") {
                Text(model.now().formatted(date: .abbreviated, time: .standard))
                    .monospacedDigit()
            }
        }

        Section("Developer — Scenarios") {
            ForEach(Self.scenarios, id: \.label) { scenario in
                Button(scenario.label) {
                    // Shift the clock first so the override's reschedule pass
                    // plans from the traveled date.
                    if let instant = scenario.day.date(at: scenario.time) {
                        model.timeTravelOffset = instant.timeIntervalSince(Date())
                    }
                    if let override = scenario.override {
                        model.setOverride(day: scenario.day, type: override)
                    }
                    navigation.selectedTab = .home
                }
            }
            Button("Clear demo overrides", role: .destructive) {
                for scenario in Self.scenarios where scenario.override != nil {
                    model.removeOverride(day: scenario.day)
                }
            }
        }

        Section("Developer — Notifications") {
            NavigationLink("Pending notification queue") {
                PendingNotificationsView()
            }
        }
    }
}

/// DEBUG-only inspector proving the schedule budget and reserved refresh slot.
struct PendingNotificationsView: View {
    @State private var items: [NotificationScheduler.PendingItem] = []
    @State private var loaded = false

    var body: some View {
        List {
            Section("\(items.count) pending (budget 57 of 64)") {
                if items.isEmpty && loaded {
                    Text("Queue is empty.")
                        .foregroundStyle(.secondary)
                }
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(.subheadline)
                        Text(item.id).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        if let fire = item.fire {
                            Text(fire.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.blue)
                        }
                    }
                }
            }
        }
        .navigationTitle("Pending Queue")
        .task {
            items = await NotificationScheduler.shared.pendingItems()
            loaded = true
        }
        .refreshable {
            items = await NotificationScheduler.shared.pendingItems()
        }
    }
}
#endif
