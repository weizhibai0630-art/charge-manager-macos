public enum ChargeBackend: String, CaseIterable, Sendable {
    case system
    case extended

    public var limitRange: ClosedRange<Int> {
        switch self {
        case .system: ChargePolicy.defaultLimit...ChargePolicy.limits.upperBound
        case .extended: ChargePolicy.limits
        }
    }

    public var limitStep: Int {
        switch self {
        case .system: 5
        case .extended: 1
        }
    }

    public func supports(_ limit: Int) -> Bool {
        switch self {
        case .system: ChargePolicy.supportsNativeLimit(limit)
        case .extended: limitRange.contains(limit)
        }
    }
}
