import SwiftUI
import ScheduleKit

/// Notification settings, one kind of alert at a time. Each opens with a
/// preview of its alert, worded by the real planner for the student's own
/// classes, so every choice below it shows what will actually arrive.
struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model

    /// Every minute from the bell itself to a quarter hour ahead.
    static let leadMinutes = Array(0...15)

    var body: some View {
        Form {
            if model.notificationAuthDenied {
                permissionSection
            }
            bellSections
            specialDaySections
        }
        // Tight enough that each preview reads as part of the card below it;
        // the section headers keep the two kinds of alert apart.
        .listSectionSpacing(12)
        .navigationTitle("Notifications")
        .task {
            await model.refreshNotificationAuthorization()
        }
    }

    private var permissionSection: some View {
        Section {
            Label {
                Text("Notifications are turned off for this app in iOS Settings. Allow them there, then try again.")
            } icon: {
                Image(systemName: "bell.slash.fill")
                    .foregroundStyle(.orange)
            }
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                Link("Open Settings", destination: url)
            }
        }
    }

    // MARK: - Before the bell

    @ViewBuilder
    private var bellSections: some View {
        if let preview = bellPreview {
            Section {
                NotificationPreview(notification: preview, symbol: "bell.fill",
                                    isOn: model.prefs.blockEndEnabled,
                                    timeFormat: model.config.timeFormat)
            } header: {
                Text("Before the Bell")
            }

            Section {
                bellControls
            }
        } else {
            Section {
                bellControls
            } header: {
                Text("Before the Bell")
            }
        }
    }

    @ViewBuilder
    private var bellControls: some View {
        Toggle("Before a period ends", isOn: featureBinding(\.blockEndEnabled))
        if model.prefs.blockEndEnabled {
            Picker("How early", selection: leadBinding) {
                ForEach(Self.leadMinutes, id: \.self) { minutes in
                    Text(Self.leadLabel(minutes)).tag(minutes)
                }
            }
            .pickerStyle(.menu)
        }
    }

    static func leadLabel(_ minutes: Int) -> String {
        minutes == 0 ? "At the bell" : "\(minutes) min before"
    }

    /// The alert before the day's last bell: the one whose wording carries
    /// the lead time.
    private var bellPreview: PlannedNotification? {
        let prefs = NotificationPrefs(blockEndEnabled: true,
                                      blockEndLeadMinutes: model.prefs.blockEndLeadMinutes)
        return NotificationPlanner.plan(days: [model.notificationPreviewDay(running: .standard)],
                                        prefs: prefs, now: .distantPast,
                                        timeFormat: model.config.timeFormat)
            .last { $0.identifier.hasPrefix("end.") }
    }

    private var leadBinding: Binding<Int> {
        Binding(
            get: { model.prefs.blockEndLeadMinutes },
            set: { newValue in model.updatePrefs { $0.blockEndLeadMinutes = newValue } })
    }

    // MARK: - Special days

    /// The same alert at two moments: the day before a special day, and that
    /// morning. Either, both, or neither.
    @ViewBuilder
    private var specialDaySections: some View {
        if let preview = specialDayPreview {
            Section {
                NotificationPreview(notification: preview, symbol: "calendar",
                                    isOn: model.prefs.dayBeforeEnabled || model.prefs.morningEnabled,
                                    timeFormat: model.config.timeFormat)
            } header: {
                Text("Special Days")
            }

            Section {
                specialDayControls
            } footer: {
                specialDayFooter
            }
        } else {
            Section {
                specialDayControls
            } header: {
                Text("Special Days")
            } footer: {
                specialDayFooter
            }
        }
    }

    @ViewBuilder
    private var specialDayControls: some View {
        SpecialDayAlertRow(title: "Night before", symbol: "moon",
                           isOn: featureBinding(\.dayBeforeEnabled),
                           time: alertTimeBinding(\.dayBeforeTime))
        SpecialDayAlertRow(title: "Morning of", symbol: "sun.max",
                           isOn: featureBinding(\.morningEnabled),
                           time: alertTimeBinding(\.morningTime))
    }

    private var specialDayFooter: some View {
        Text("For days on a different schedule, like Late Arrival or Activity Period. Night before also covers days off.")
    }

    /// The alert for a Late Arrival day: the night-before one when it's on or
    /// when neither is, otherwise the morning one.
    private var specialDayPreview: PlannedNotification? {
        let nightBefore = model.prefs.dayBeforeEnabled || !model.prefs.morningEnabled
        let prefs = NotificationPrefs(morningEnabled: !nightBefore,
                                      morningTime: model.prefs.morningTime,
                                      dayBeforeEnabled: nightBefore,
                                      dayBeforeTime: model.prefs.dayBeforeTime)
        return NotificationPlanner.plan(days: [model.notificationPreviewDay(running: .lateArrival)],
                                        prefs: prefs, now: .distantPast,
                                        timeFormat: model.config.timeFormat)
            .first
    }

    private func alertTimeBinding(_ time: WritableKeyPath<NotificationPrefs, HourMinute>) -> Binding<Date> {
        Binding(
            get: {
                model.today.date(at: model.prefs[keyPath: time]) ?? Date()
            },
            set: { newValue in
                let components = SchoolTime.calendar.dateComponents([.hour, .minute], from: newValue)
                guard let hour = components.hour, let minute = components.minute else { return }
                model.updatePrefs { $0[keyPath: time] = HourMinute(hour: hour, minute: minute) }
            })
    }

    /// Turning a notification on asks for permission first; see
    /// `AppModel.setNotificationFeatureEnabled`.
    private func featureBinding(_ feature: WritableKeyPath<NotificationPrefs, Bool>) -> Binding<Bool> {
        Binding(
            get: { model.prefs[keyPath: feature] },
            set: { newValue in model.setNotificationFeatureEnabled(feature, newValue) })
    }
}

// MARK: - Preview banner

/// A notification drawn the way iOS shows one, dimmed while its alert is off.
private struct NotificationPreview: View {
    let notification: PlannedNotification
    let symbol: String
    let isOn: Bool
    let timeFormat: TimeFormatPref

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var iconSize = 38.0

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                // The text gets the full width; the icon and time share
                // a row above it.
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        icon
                        Spacer(minLength: 8)
                        time(notification)
                    }
                    title(notification)
                    message(notification)
                }
            } else {
                HStack(spacing: 12) {
                    icon
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            title(notification)
                            Spacer(minLength: 8)
                            time(notification)
                        }
                        message(notification)
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color(.tertiarySystemBackground),
                    in: .rect(cornerRadius: 22, style: .continuous))
        .opacity(isOn ? 1 : 0.4)
        .animation(.default, value: isOn)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview")
        .accessibilityValue(spokenValue(notification))
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    private var icon: some View {
        Image(systemName: symbol)
            .font(.system(size: iconSize * 0.5, weight: .semibold))
            .foregroundStyle(StevensonPalette.onAccent)
            .frame(width: iconSize, height: iconSize)
            .background(StevensonPalette.accent,
                        in: .rect(cornerRadius: iconSize * 0.24, style: .continuous))
    }

    private func title(_ notification: PlannedNotification) -> some View {
        Text(notification.title)
            .font(.subheadline.weight(.semibold))
    }

    private func message(_ notification: PlannedNotification) -> some View {
        Text(notification.body)
            .font(.subheadline)
    }

    private func time(_ notification: PlannedNotification) -> some View {
        Text(fireTime(notification))
            .font(.footnote)
            .foregroundStyle(.secondary)
    }

    private func fireTime(_ notification: PlannedNotification) -> String {
        notification.fireDate().map { TimeDisplay.time($0, timeFormat) } ?? ""
    }

    private func spokenValue(_ notification: PlannedNotification) -> String {
        let parts = [isOn ? nil : "Off", notification.title, notification.body, fireTime(notification)]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: - Special-day rows

/// One moment for the special-day alert: its name, the time it fires, and a
/// switch. Moves the time and switch under the name when they don't fit
/// beside it, as at the larger text sizes.
private struct SpecialDayAlertRow: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool
    @Binding var time: Date

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                label
                Spacer()
                timePicker
                toggle
            }
            VStack(alignment: .leading) {
                label
                HStack {
                    timePicker
                    Spacer()
                    toggle
                }
            }
        }
        // VoiceOver reads a compact DatePicker as "Time Picker" whatever its
        // label, so keep each time with its switch under the row's name.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }

    private var label: some View {
        Label(title, systemImage: symbol)
            // The switch says the name.
            .accessibilityHidden(true)
    }

    private var timePicker: some View {
        DatePicker("Alert time", selection: $time, displayedComponents: .hourAndMinute)
            .labelsHidden()
            // Pin to Chicago so the displayed hour matches the stored
            // HourMinute regardless of the device's own timezone.
            .environment(\.calendar, SchoolTime.calendar)
            .environment(\.timeZone, SchoolTime.timeZone)
    }

    private var toggle: some View {
        Toggle(title, isOn: $isOn)
            .labelsHidden()
            // Name and state first, then the time it fires.
            .accessibilitySortPriority(1)
    }
}
