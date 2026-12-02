import SwiftUI
import ScheduleKit

/// How long before a class ends its heads-up arrives. Settings and onboarding
/// both show it under the heads-up switch.
struct HeadsUpLeadTimeStepper: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let minutes = model.prefs.blockEndLeadMinutes
        Stepper(minutes == 0 ? "Alert at the bell" : "Lead time: \(minutes) min",
                value: Binding(
                    get: { model.prefs.blockEndLeadMinutes },
                    set: { newValue in model.updatePrefs { $0.blockEndLeadMinutes = newValue } }),
                in: 0...15)
    }
}

/// When a special-day alert arrives: the day before or the morning of.
/// Settings and onboarding both show it under the alert's switch.
struct AlertTimePicker: View {
    @Environment(AppModel.self) private var model
    let time: WritableKeyPath<NotificationPrefs, HourMinute>

    var body: some View {
        DatePicker("Alert time", selection: selection, displayedComponents: .hourAndMinute)
            // Pin to Chicago so the displayed hour matches the stored
            // HourMinute regardless of the device's own timezone.
            .environment(\.calendar, SchoolTime.calendar)
            .environment(\.timeZone, SchoolTime.timeZone)
    }

    private var selection: Binding<Date> {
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
}
