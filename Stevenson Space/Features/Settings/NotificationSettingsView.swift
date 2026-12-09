import SwiftUI
import ScheduleKit

/// Notification settings, one card per kind of alert. Each card opens with a
/// preview of its alert, worded by the real planner for the student's own
/// classes, so every choice below it shows what will actually arrive.
struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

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
        Section {
            NotificationPreview(notification: bellPreview, symbol: "bell.fill",
                                isOn: model.prefs.blockEndEnabled,
                                timeFormat: model.config.timeFormat)
        } header: {
            Text("Before the Bell")
        }

        Section {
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
        Section {
            NotificationPreview(notification: specialDayPreview, symbol: "calendar",
                                isOn: model.prefs.dayBeforeEnabled || model.prefs.morningEnabled,
                                timeFormat: model.config.timeFormat)
        } header: {
            Text("Special Days")
        }

        Section {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 10))
                : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
            layout {
                AlertTimingTile(title: "Night before", symbol: "moon",
                                isOn: featureBinding(\.dayBeforeEnabled),
                                time: alertTimeBinding(\.dayBeforeTime))
                AlertTimingTile(title: "Morning of", symbol: "sun.max",
                                isOn: featureBinding(\.morningEnabled),
                                time: alertTimeBinding(\.morningTime))
            }
            // Equal heights side by side.
            .fixedSize(horizontal: false, vertical: true)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Text("On days with a different bell schedule, like Late Arrival and assemblies, and on e-learning days. The night-before alert also covers days off, like holidays and breaks.")
        }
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
    let notification: PlannedNotification?
    let symbol: String
    let isOn: Bool
    let timeFormat: TimeFormatPref

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var iconSize = 38.0

    var body: some View {
        if let notification {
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

// MARK: - Special-day timing tiles

/// One moment for the special-day alert: a check-style toggle, with the time
/// it fires beneath it.
private struct AlertTimingTile: View {
    let title: String
    let symbol: String
    @Binding var isOn: Bool
    @Binding var time: Date

    private let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(AlertTimingToggleStyle(symbol: symbol))

            DatePicker("\(title) alert time", selection: $time, displayedComponents: .hourAndMinute)
                .labelsHidden()
                // Pin to Chicago so the displayed hour matches the stored
                // HourMinute regardless of the device's own timezone.
                .environment(\.calendar, SchoolTime.calendar)
                .environment(\.timeZone, SchoolTime.timeZone)
                .padding([.horizontal, .bottom], 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(.secondarySystemGroupedBackground), in: shape)
        .overlay {
            shape.strokeBorder(.tint, lineWidth: 2)
                .opacity(isOn ? 1 : 0)
        }
        .animation(.default, value: isOn)
        // VoiceOver reads a compact DatePicker as "Time Picker" whatever its
        // label, so keep each time with its toggle under the tile's name.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// The tile's tappable top half: a symbol and a check circle over the title.
/// Built on a Button, so it keeps a toggle's behavior for touch, keyboard and
/// VoiceOver.
private struct AlertTimingToggleStyle: ToggleStyle {
    let symbol: String

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Content(symbol: symbol, isOn: configuration.isOn, label: configuration.label)
        }
        .buttonStyle(.plain)
    }

    private struct Content: View {
        let symbol: String
        let isOn: Bool
        let label: Configuration.Label

        /// One height for every tile's symbol row: the sun stands taller than
        /// the moon, and the titles below them should line up.
        @ScaledMetric(relativeTo: .title3) private var symbolRowHeight = 28.0

        var body: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                    Spacer()
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                }
                .font(.title3)
                .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(height: symbolRowHeight)
                .accessibilityHidden(true)

                label
                    .font(.headline)
                    .foregroundStyle(isOn ? .primary : .secondary)
            }
            .padding([.horizontal, .top], 14)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        }
    }
}

// MARK: - Settings summary

extension NotificationPrefs {
    /// What's on, in a line, for the Settings row: "5 min before the bell ·
    /// Special days the night before and that morning".
    var settingsSummary: String {
        summaryParts.isEmpty ? "Off" : summaryParts.joined(separator: " · ")
    }

    /// The same line for VoiceOver, which can skip the middle dot.
    var spokenSettingsSummary: String {
        summaryParts.isEmpty ? "Off" : summaryParts.joined(separator: ", ")
    }

    private var summaryParts: [String] {
        var parts: [String] = []
        if blockEndEnabled {
            parts.append(blockEndLeadMinutes == 0 ? "At the bell" : "\(blockEndLeadMinutes) min before the bell")
        }
        switch (dayBeforeEnabled, morningEnabled) {
        case (true, true): parts.append("Special days the night before and that morning")
        case (true, false): parts.append("Special days the night before")
        case (false, true): parts.append("Special days that morning")
        case (false, false): break
        }
        return parts
    }
}
