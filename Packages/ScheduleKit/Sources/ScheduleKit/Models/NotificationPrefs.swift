import Foundation

/// Notification preferences. Everything defaults to OFF — an app that spams a
/// student during class gets deleted.
public struct NotificationPrefs: Equatable, Sendable {
    public var blockEndEnabled: Bool
    /// Minutes before a block ends to fire the heads-up.
    public var blockEndLeadMinutes: Int
    /// The special-day alert on the morning of the day itself.
    public var morningEnabled: Bool
    /// Wall-clock time for the non-standard-day morning alert.
    public var morningTime: HourMinute
    /// The same special-day alert, a calendar day early.
    public var dayBeforeEnabled: Bool
    /// Wall-clock time, on the day before, for the day-before alert.
    public var dayBeforeTime: HourMinute

    public init(blockEndEnabled: Bool = false,
                blockEndLeadMinutes: Int = 5,
                morningEnabled: Bool = false,
                morningTime: HourMinute = HourMinute(hour: 7, minute: 0),
                dayBeforeEnabled: Bool = false,
                dayBeforeTime: HourMinute = HourMinute(hour: 20, minute: 0)) {
        self.blockEndEnabled = blockEndEnabled
        // A negative lead would schedule an alert after the block ends; floor at 0.
        self.blockEndLeadMinutes = max(0, blockEndLeadMinutes)
        self.morningEnabled = morningEnabled
        self.morningTime = morningTime
        self.dayBeforeEnabled = dayBeforeEnabled
        self.dayBeforeTime = dayBeforeTime
    }

    public var anyEnabled: Bool { blockEndEnabled || morningEnabled || dayBeforeEnabled }
}

extension NotificationPrefs: Codable {
    private enum CodingKeys: String, CodingKey {
        case blockEndEnabled, blockEndLeadMinutes, morningEnabled, morningTime
        case dayBeforeEnabled, dayBeforeTime
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blockEndEnabled = try c.decodeIfPresent(Bool.self, forKey: .blockEndEnabled) ?? false
        blockEndLeadMinutes = max(0, try c.decodeIfPresent(Int.self, forKey: .blockEndLeadMinutes) ?? 5)
        morningEnabled = try c.decodeIfPresent(Bool.self, forKey: .morningEnabled) ?? false
        morningTime = try c.decodeIfPresent(HourMinute.self, forKey: .morningTime)
            ?? HourMinute(hour: 7, minute: 0)
        dayBeforeEnabled = try c.decodeIfPresent(Bool.self, forKey: .dayBeforeEnabled) ?? false
        dayBeforeTime = try c.decodeIfPresent(HourMinute.self, forKey: .dayBeforeTime)
            ?? HourMinute(hour: 20, minute: 0)
    }
}
