public enum BatteryPowerSource: Equatable, Sendable {
    case battery
    case external
    case unknown
}

public struct BatterySnapshot: Equatable, Sendable {
    public let percentage: Int?
    public let powerSource: BatteryPowerSource
    public let isCharging: Bool

    public static let unavailable = BatterySnapshot(percentage: nil, powerSource: .unknown, isCharging: false)

    public init(percentage: Int?, powerSource: BatteryPowerSource, isCharging: Bool) {
        self.percentage = percentage.flatMap { (0...100).contains($0) ? $0 : nil }
        self.powerSource = powerSource
        self.isCharging = isCharging
    }
}
