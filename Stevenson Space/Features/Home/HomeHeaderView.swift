import SwiftUI
import ScheduleKit

/// Zone 1 — the schedule-type indicator. Quiet on Standard days, loud on
/// anything else, with a badge for manual overrides.
struct HomeHeaderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorSchemeContrast) private var contrast
    let timeline: DayTimeline

    var body: some View {
        let isStandard = timeline.isStandardSchedule

        VStack(alignment: .leading, spacing: 8) {
            if isStandard {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                    Text(timeline.scheduleLabel)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            } else {
                let accent = ScheduleStyle.badgeFill(for: timeline.family, contrast: contrast)
                Label(timeline.scheduleLabel, systemImage: ScheduleStyle.icon(for: timeline.family))
                    .font(.headline)
                    .foregroundStyle(.contrasting(on: accent))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(accent))
            }

            if let note = timeline.dayNote {
                Text(note)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
            }

            if timeline.provenance == .override {
                overrideBadge
            }

            if model.map == nil {
                Label("Special schedules not synced yet", systemImage: "wifi.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Only the icon takes the tint: tinted caption text on its own tinted
    /// fill stays under 4.5:1 in light mode, even with Increase Contrast.
    private var overrideBadge: some View {
        Label {
            Text("Manual override")
        } icon: {
            Image(systemName: "pencil")
                .foregroundStyle(.blue)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.blue.opacity(0.15)))
    }
}
