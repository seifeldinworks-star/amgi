/// How many automatic backups to keep besides those of today and yesterday.
/// Saved in the collection, so Anki on the computer goes by the same numbers.
public struct BackupLimits: Sendable, Equatable {
    public var daily: Int
    public var weekly: Int
    public var monthly: Int
    /// For Anki on the computer. The phone has its own setting for how often.
    public var minimumIntervalMinutes: Int

    public init(daily: Int, weekly: Int, monthly: Int, minimumIntervalMinutes: Int) {
        self.daily = daily
        self.weekly = weekly
        self.monthly = monthly
        self.minimumIntervalMinutes = minimumIntervalMinutes
    }
}
