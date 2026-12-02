import Foundation

/// One notification the app intends to schedule. Pure data — the app target
/// maps it onto UNUserNotificationCenter; nothing here imports UserNotifications
/// so the planner tests run on any platform.
public struct PlannedNotification: Equatable, Hashable, Sendable {
    public let identifier: String
    /// The day it fires on. A day-before alert fires the day ahead of the one
    /// it describes; its identifier names the day it describes.
    public let day: DayKey
    /// Chicago wall-clock fire time.
    public let time: HourMinute
    public let title: String
    public let body: String

    public func fireDate(calendar: Calendar = SchoolTime.calendar) -> Date? {
        day.date(at: time, calendar: calendar)
    }
}

/// Computes the full desired notification set from resolved timelines.
///
/// Identifier scheme (stable, prefix-enumerable):
///   `end.<yyyy-mm-dd>.<blockID>` — block-end heads-up
///   `morning.<yyyy-mm-dd>`       — non-standard-day morning alert
///   `daybefore.<yyyy-mm-dd>`     — the same alert fired the day before, and
///                                  the heads-up before a run of days off
///   `refresh.<yyyy-mm-dd>`       — reminder to replenish a truncated queue
///
/// Pass a few days before the first one to cover: a day off looks back to the
/// last weekday before it to tell whether it starts a run of days off.
///
/// Budgeting: iOS holds at most 64 pending local notifications; we cap schedule
/// alerts at 56 and reserve one additional slot for a refresh reminder. Whole
/// days are packed chronologically so coverage never silently ends mid-day
/// (except day one, which is always included even if it must be truncated).
public enum NotificationPlanner {
    public static let identifierPrefixes = ["end.", "morning.", "daybefore.", "refresh."]
    public static let defaultBudget = 56

    public static func plan(days: [DayTimeline],
                            prefs: NotificationPrefs,
                            now: Date,
                            timeFormat: TimeFormatPref = .twelveHour,
                            budget: Int = defaultBudget,
                            calendar: Calendar = SchoolTime.calendar) -> [PlannedNotification] {
        guard prefs.anyEnabled else { return [] }

        let scheduleBudget = max(0, min(budget, Self.defaultBudget))
        var result: [PlannedNotification] = []
        var exhaustedBudget = false

        let sortedDays = days.sorted(by: { $0.day < $1.day })
        for timeline in sortedDays {
            var bundle: [PlannedNotification] = []

            // A day-before alert travels in the bundle of the day it describes,
            // so a day dropped for budget loses its heads-up too.
            for timing in SpecialDayTiming.allCases where timing.isEnabled(in: prefs) {
                if let alert = specialDayAlert(for: timeline, timing: timing, prefs: prefs,
                                               days: sortedDays, timeFormat: timeFormat,
                                               calendar: calendar),
                   let fire = alert.fireDate(calendar: calendar), fire > now {
                    bundle.append(alert)
                }
            }

            if prefs.blockEndEnabled, timeline.kind == .school {
                let lead = TimeInterval(prefs.blockEndLeadMinutes * 60)
                for (index, span) in timeline.moments.enumerated() where span.role.isAttended {
                    // Blocks shorter than the lead would alert before they start.
                    guard span.end.timeIntervalSince(span.start) > lead else { continue }
                    let fire = span.end.addingTimeInterval(-lead)
                    guard fire > now else { continue }

                    let next = timeline.moments.dropFirst(index + 1).first { $0.role.isAttended }
                    let title: String
                    let body: String
                    if let next {
                        title = "Next: \(next.displayName)"
                        let startTime = Self.timeString(next.start, timeFormat)
                        if let room = next.room {
                            body = "Room \(room) · Starts at \(startTime)"
                        } else {
                            body = "Starts at \(startTime)"
                        }
                    } else {
                        // Zero lead means "at the bell" — phrase it as such.
                        title = prefs.blockEndLeadMinutes == 0
                            ? "\(span.displayName) is over"
                            : "\(span.displayName) ends in \(prefs.blockEndLeadMinutes) min"
                        body = timeline.moments.last?.role == .free
                            ? "You're free for the rest of the day"
                            : "Last block of the day"
                    }
                    let fireComponents = calendar.dateComponents(
                        [.hour, .minute], from: fire)
                    bundle.append(PlannedNotification(
                        identifier: "end.\(timeline.day).\(span.id)",
                        day: timeline.day,
                        time: HourMinute(hour: fireComponents.hour ?? 0,
                                         minute: fireComponents.minute ?? 0),
                        title: title,
                        body: body))
                }
            }

            guard !bundle.isEmpty else { continue }
            if result.count + bundle.count > scheduleBudget {
                exhaustedBudget = true
                if result.isEmpty {
                    result.append(contentsOf: bundle.prefix(scheduleBudget))
                }
                break
            }
            result.append(contentsOf: bundle)
        }

        if exhaustedBudget, let finalCoveredDay = result.last?.day,
           let firstCoveredAlert = result.first(where: { $0.day == finalCoveredDay }) {
            let reminder = PlannedNotification(
                identifier: "refresh.\(finalCoveredDay)",
                day: finalCoveredDay,
                time: prefs.morningEnabled ? prefs.morningTime : firstCoveredAlert.time,
                title: "Refresh your class notifications",
                body: "Open the app to keep receiving class reminders.")
            if let fire = reminder.fireDate(calendar: calendar), fire > now {
                result.append(reminder)
            }
        }

        return result
    }

    /// When a special-day alert fires, in the order a student would get them.
    private enum SpecialDayTiming: CaseIterable {
        case dayBefore
        case morningOf

        func isEnabled(in prefs: NotificationPrefs) -> Bool {
            switch self {
            case .dayBefore: return prefs.dayBeforeEnabled
            case .morningOf: return prefs.morningEnabled
            }
        }
    }

    /// Special-day alerts fire only for days a student must plan differently:
    /// non-standard bell schedules (Summer School aside) and async days, and —
    /// the day before only — the first weekday of a run of days off. Weekends
    /// stay silent, and so does the morning of a day off: a 7 AM "no school"
    /// alert is how apps get deleted. The day-before alert fires on the
    /// calendar day before, so a special Monday is announced on Sunday, after
    /// the weekend rather than before it.
    private static func specialDayAlert(for timeline: DayTimeline,
                                        timing: SpecialDayTiming,
                                        prefs: NotificationPrefs,
                                        days: [DayTimeline],
                                        timeFormat: TimeFormatPref,
                                        calendar: Calendar) -> PlannedNotification? {
        let identifier: String
        let fireDay: DayKey
        let time: HourMinute
        let dayWord: String
        switch timing {
        case .dayBefore:
            identifier = "daybefore.\(timeline.day)"
            fireDay = timeline.day.advanced(by: -1, calendar: calendar)
            time = prefs.dayBeforeTime
            dayWord = "Tomorrow"
        case .morningOf:
            identifier = "morning.\(timeline.day)"
            fireDay = timeline.day
            time = prefs.morningTime
            dayWord = "Today"
        }

        switch timeline.kind {
        case .school where !timeline.isStandardSchedule && !isSummerSchool(timeline):
            var title = "\(dayWord): \(timeline.scheduleLabel)"
            if let note = timeline.dayNote {
                title += " — \(note)"
            }
            let body: String
            if let first = timeline.moments.first {
                body = "\(first.displayName) starts at \(Self.timeString(first.start, timeFormat))."
            } else {
                body = "Check the app for \(dayWord.lowercased())'s schedule."
            }
            return PlannedNotification(identifier: identifier, day: fireDay,
                                       time: time, title: title, body: body)
        case .asynchronous:
            return PlannedNotification(
                identifier: identifier, day: fireDay, time: time,
                // The morning-of alert arrives on the day itself, so only the
                // early one needs to say which day it means.
                title: timing == .dayBefore
                    ? "Tomorrow: Asynchronous E-Learning Day"
                    : "Asynchronous E-Learning Day",
                body: "There is no bell schedule \(dayWord.lowercased()).")
        case .noSchool, .breakDay:
            guard timing == .dayBefore,
                  startsTimeOff(timeline, days: days, calendar: calendar) else { return nil }
            var title = "\(dayWord): \(timeline.scheduleLabel)"
            if let note = timeline.dayNote {
                title += " — \(note)"
            }
            let body: String
            if let resume = days.first(where: { $0.day > timeline.day && isInSession($0) }),
               let resumeDate = resume.day.date(calendar: calendar) {
                body = "School resumes \(resumeDayFormatter.string(from: resumeDate))."
            } else {
                body = timeline.kind == .noSchool ? "Enjoy the day off." : "Enjoy the break."
            }
            return PlannedNotification(identifier: identifier, day: fireDay,
                                       time: time, title: title, body: body)
        default:
            return nil
        }
    }

    /// A weekday off whose last weekday before it was in session: a Monday
    /// holiday, the first day of Thanksgiving, the Monday a break starts. Not
    /// the second day of a run, and not a weekend inside a break. When that
    /// weekday wasn't passed in, it stays quiet rather than guess.
    private static func startsTimeOff(_ timeline: DayTimeline, days: [DayTimeline],
                                      calendar: Calendar) -> Bool {
        guard !timeline.day.isWeekend else { return false }
        var previous = timeline.day.advanced(by: -1, calendar: calendar)
        while previous.isWeekend {
            previous = previous.advanced(by: -1, calendar: calendar)
        }
        guard let before = days.first(where: { $0.day == previous }) else { return false }
        return isInSession(before)
    }

    private static func isInSession(_ timeline: DayTimeline) -> Bool {
        switch timeline.kind {
        case .school: return !isSummerSchool(timeline)
        case .asynchronous: return true
        default: return false
        }
    }

    /// Summer School is its own session, which most students never attend:
    /// its days get no alert, and a day off inside it isn't announced.
    private static func isSummerSchool(_ timeline: DayTimeline) -> Bool {
        timeline.family == .summer
    }

    private static func makeFormatter(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.dateFormat = format
        formatter.timeZone = SchoolTime.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter
    }

    private static let twelveHourFormatter = makeFormatter("h:mm a")
    private static let twentyFourHourFormatter = makeFormatter("H:mm")
    private static let resumeDayFormatter = makeFormatter("EEEE, MMM d")

    private static func uses24Hour(_ pref: TimeFormatPref) -> Bool {
        switch pref {
        case .twentyFourHour: return true
        case .twelveHour: return false
        case .system:
            return DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?
                .contains("H") ?? false
        }
    }

    /// Mirrors the app's `TimeDisplay.time` rule so notification bodies match
    /// what Home shows; reuses static formatters rather than building one per call.
    private static func timeString(_ date: Date, _ pref: TimeFormatPref) -> String {
        (uses24Hour(pref) ? twentyFourHourFormatter : twelveHourFormatter).string(from: date)
    }
}
