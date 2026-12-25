import Foundation

/// One timed block in a bell table (times are wall-clock; interval is half-open
/// [start, end) when materialized).
public struct Block: Hashable, Codable, Sendable {
    public var id: PeriodID
    public var half: Half?
    public var start: HourMinute
    public var end: HourMinute

    public init(id: PeriodID, half: Half? = nil, start: HourMinute, end: HourMinute) {
        self.id = id
        self.half = half
        self.start = start
        self.end = end
    }
}

/// The family a bell table belongs to. Remote map keys resolve to a family.
public enum BellFamily: String, Codable, CaseIterable, Hashable, Sendable {
    case standard
    case lateArrival
    case odyssey
    case activityPeriod
    case pmAssembly
    case summer

    public var displayName: String {
        switch self {
        case .standard: return "Standard Schedule"
        case .lateArrival: return "Late Arrival"
        case .odyssey: return "Odyssey"
        case .activityPeriod: return "Activity Period"
        case .pmAssembly: return "PM Assembly"
        case .summer: return "Summer School"
        }
    }
}

/// A complete bundled bell table for one schedule type.
public struct BellSchedule: Hashable, Sendable {
    public let id: String
    public let family: BellFamily
    public let displayName: String
    /// The day's spine, in the order the day runs.
    public let fullBlocks: [Block]
    /// A/B subdivision rows (only Standard, Activity Period, PM Assembly).
    /// Used solely to render the user's lunch/advisory period.
    public let abBlocks: [Block]

    public var hasABVariants: Bool { !abBlocks.isEmpty }

    /// The A and B rows for a numbered period, in half order.
    public func abBlocks(forPeriod number: Int) -> [Block] {
        abBlocks
            .filter { $0.id == .period(number) }
            .sorted { ($0.half == .a ? 0 : 1) < ($1.half == .a ? 0 : 1) }
    }
}
