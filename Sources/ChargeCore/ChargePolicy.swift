import Foundation

public enum ChargePolicy {
    public static let limits = 40...100
    public static let defaultLimit = 80
    public static let defaultPresets = [50, 80, 100]
    public static let nativeLimits = [80, 85, 90, 95, 100]
    public static let maintenanceInterval: TimeInterval = 30

    public static func supportsNativeLimit(_ limit: Int) -> Bool {
        nativeLimits.contains(limit)
    }

    public static func parsePresets(_ texts: [String]) throws -> [Int] {
        guard texts.count == defaultPresets.count else {
            throw PresetValidationError.invalidCount
        }

        return try texts.enumerated().map { index, text in
            let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let value = Int(input), limits.contains(value) else {
                throw PresetValidationError.invalidValue(slot: index + 1)
            }
            return value
        }
    }
}

public enum PresetValidationError: LocalizedError, Equatable, Sendable {
    case invalidCount
    case invalidValue(slot: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidCount:
            "请填写三个充电预设。"
        case .invalidValue(let slot):
            "第 \(slot) 档请输入 \(ChargePolicy.limits.lowerBound) 到 \(ChargePolicy.limits.upperBound) 之间的整数。"
        }
    }
}
