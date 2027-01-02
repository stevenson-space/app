import Foundation
import ScheduleKit

/// A few minutes before the end of a class of the student's own, for the scenes
/// that show the app from outside it.
struct SampleClass {
    let block: ResolvedBlock
    /// The alert at the student's chosen lead time.
    let alert: PlannedNotification
    /// The demo clock needs time to count down even for an at-the-bell alert.
    let time: Date

    /// How long is left of the class at `time`.
    var remaining: TimeInterval { block.end.timeIntervalSince(time) }

    /// The first named class of a Standard day, or its second period (falling back to the first).
    init?(in model: AppModel) {
        let day = model.notificationPreviewDay(running: .standard)
        let named = Set(model.config.customizations.compactMap { $0.value.name?.nilIfBlank })
        let classes = day.blocks.filter { $0.role == .classPeriod }
        guard let block = classes.first(where: { named.contains($0.displayName) }) ?? classes.dropFirst().first ?? classes.first else { return nil }
        let prefs = NotificationPrefs(blockEndEnabled: true, blockEndLeadMinutes: model.prefs.blockEndLeadMinutes)
        let alerts = NotificationPlanner.plan(days: [day], prefs: prefs, now: .distantPast, timeFormat: model.config.timeFormat)
        for alert in alerts where alert.identifier.hasPrefix("end.") {
            if let time = alert.fireDate(), time >= block.start, time <= block.end {
                self.block = block
                self.alert = alert
                self.time = min(time, block.end.addingTimeInterval(-60))
                return
            }
        }
        return nil
    }
}
