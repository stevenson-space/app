import Foundation
import ScheduleKit

/// A few minutes before the end of a class of the student's own, for the scenes
/// that show the app from outside it.
struct SampleClass {
    let block: ResolvedBlock
    /// The alert the app would send then, and when that is.
    let alert: PlannedNotification
    let time: Date

    /// How long is left of the class at `time`.
    var remaining: TimeInterval { block.end.timeIntervalSince(time) }

    /// The first named class of a Standard day, or its second period.
    init?(in model: AppModel) {
        let day = model.notificationPreviewDay(running: .standard)
        let named = Set(model.config.customizations.compactMap { $0.value.name?.nilIfBlank })
        let classes = day.blocks.filter { $0.role == .classPeriod }
        guard let block = classes.first(where: { named.contains($0.displayName) }) ?? classes.dropFirst().first else { return nil }
        let prefs = NotificationPrefs(blockEndEnabled: true, blockEndLeadMinutes: max(model.prefs.blockEndLeadMinutes, 1))
        let alerts = NotificationPlanner.plan(days: [day], prefs: prefs, now: .distantPast, timeFormat: model.config.timeFormat)
        for alert in alerts where alert.identifier.hasPrefix("end.") {
            if let time = alert.fireDate(), time >= block.start, time <= block.end {
                (self.block, self.alert, self.time) = (block, alert, time)
                return
            }
        }
        return nil
    }
}
