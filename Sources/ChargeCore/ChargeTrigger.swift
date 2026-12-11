public enum ChargeTrigger: String, Sendable {
    case startup
    case manual
    case preset
    case maintenance
    case wake
    case powerChange
}

public enum ChargeLogResult: Sendable {
    case succeeded
    case failed
}
