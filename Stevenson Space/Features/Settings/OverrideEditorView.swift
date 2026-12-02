import SwiftUI
import ScheduleKit

/// Manual day-type override: for the morning the school changes plans at 6 AM
/// or the map is wrong. Keyed to a single date; sync never touches it.
struct OverrideEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var selectedDate = Date()
    @State private var choice: Choice? = nil
    @State private var initialized = false
    @State private var saves = 0

    enum Choice: String, CaseIterable, Identifiable {
        case standard, lateArrival, odyssey, activityPeriod, pmAssembly
        #if DEBUG
        case summer
        #endif
        case noSchool, asynchronous

        var id: String { rawValue }

        var label: String {
            switch self {
            case .standard: return "Standard Schedule"
            case .lateArrival: return "Late Arrival"
            case .odyssey: return "Odyssey"
            case .activityPeriod: return "Activity Period"
            case .pmAssembly: return "PM Assembly"
            #if DEBUG
            case .summer: return "Summer School"
            #endif
            case .noSchool: return "No School"
            case .asynchronous: return "Asynchronous E-Learning"
            }
        }

        var overrideType: OverrideType {
            switch self {
            case .standard: return .bell(family: .standard)
            case .lateArrival: return .bell(family: .lateArrival)
            case .odyssey: return .bell(family: .odyssey)
            case .activityPeriod: return .bell(family: .activityPeriod)
            case .pmAssembly: return .bell(family: .pmAssembly)
            #if DEBUG
            case .summer: return .bell(family: .summer)
            #endif
            case .noSchool: return .noSchool
            case .asynchronous: return .asynchronous
            }
        }
    }

    private var dateRange: ClosedRange<Date> {
        guard let firstYear = SchoolYearCatalog.years.first,
              let lastYear = SchoolYearCatalog.years.last else {
            let now = Date()
            return now...now
        }
        let start = firstYear.firstDay.date() ?? Date()
        let end = lastYear.lastDay.date(at: HourMinute(hour: 23, minute: 59)) ?? Date()
        return start <= end ? start...end : end...start
    }

    private var selectedDay: DayKey { DayKey(date: selectedDate) }

    var body: some View {
        Form {
            Section {
                DatePicker("Date", selection: $selectedDate,
                           in: dateRange, displayedComponents: .date)
                    .environment(\.calendar, SchoolTime.calendar)
                    .environment(\.timeZone, SchoolTime.timeZone)
                Picker("Schedule", selection: $choice) {
                    if choice == nil {
                        Text("Choose a schedule").tag(nil as Choice?)
                    }
                    ForEach(Choice.allCases) { option in
                        Text(option.label).tag(Optional(option))
                    }
                }
                if choice == nil, let family = model.timeline(for: selectedDay).family {
                    Text("This day uses \(family.displayName). Choose a schedule to replace it, or go back to keep it unchanged.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button("Save Override") {
                    guard let choice else { return }
                    model.setOverride(day: selectedDay, type: choice.overrideType)
                    saves += 1
                    dismiss()
                }
                .disabled(choice == nil)
                if model.overrides.contains(where: { $0.day == selectedDay }) {
                    Button("Remove Override for This Date", role: .destructive) {
                        model.removeOverride(day: selectedDay)
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle("Schedule Override")
        .sensoryFeedback(.success, trigger: saves)
        .onAppear {
            guard !initialized else { return }
            initialized = true
            // Use the app's "today" within the school year.
            let date = model.today.date() ?? Date()
            selectedDate = min(max(date, dateRange.lowerBound), dateRange.upperBound)
            prefill(for: DayKey(date: selectedDate))
        }
        .onChange(of: selectedDate) {
            prefill(for: selectedDay)
        }
    }

    private func prefill(for day: DayKey) {
        // Always reset from this date's effective schedule. Carrying a previous
        // date's draft into a new date can unintentionally hide its lunch menu.
        let timeline = model.timeline(for: day)
        if let family = timeline.family {
            switch family {
            case .standard: choice = .standard
            case .lateArrival: choice = .lateArrival
            case .odyssey: choice = .odyssey
            case .activityPeriod: choice = .activityPeriod
            case .pmAssembly: choice = .pmAssembly
            #if DEBUG
            case .summer: choice = .summer
            #else
            case .summer:
                // Require an explicit replacement for a schedule that cannot
                // be selected in this build.
                choice = nil
            #endif
            }
        } else {
            switch timeline.kind {
            case .noSchool: choice = .noSchool
            case .asynchronous: choice = .asynchronous
            default: choice = .standard
            }
        }
    }
}
