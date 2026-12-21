import Foundation

struct ReminderSettings {
    static let intervalRange = 1...180
    static let breakRange = 1...60
    static let defaultIntervalMinutes = 45
    static let defaultBreakMinutes = 5
    private static let intervalKey = "reminder.intervalMinutes"
    private static let breakKey = "reminder.breakMinutes"

    var intervalMinutes: Int
    var breakMinutes: Int
    var intervalSeconds: TimeInterval { TimeInterval(intervalMinutes * 60) }
    var breakSeconds: TimeInterval { TimeInterval(breakMinutes * 60) }

    init(defaults: UserDefaults) {
        intervalMinutes = Self.clamped(
            defaults.object(forKey: Self.intervalKey) as? Int ?? Self.defaultIntervalMinutes,
            to: Self.intervalRange
        )
        breakMinutes = Self.clamped(
            defaults.object(forKey: Self.breakKey) as? Int ?? Self.defaultBreakMinutes,
            to: Self.breakRange
        )
    }

    mutating func save(intervalMinutes: Int, breakMinutes: Int, defaults: UserDefaults) {
        self.intervalMinutes = Self.clamped(intervalMinutes, to: Self.intervalRange)
        self.breakMinutes = Self.clamped(breakMinutes, to: Self.breakRange)
        defaults.set(self.intervalMinutes, forKey: Self.intervalKey)
        defaults.set(self.breakMinutes, forKey: Self.breakKey)
    }

    private static func clamped(_ minutes: Int, to range: ClosedRange<Int>) -> Int {
        min(max(minutes, range.lowerBound), range.upperBound)
    }
}
