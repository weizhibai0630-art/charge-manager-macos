import Foundation

public enum ChargeAppearance: String, Codable, CaseIterable, Sendable {
    case system
    case light
    case dark
}

public struct ChargeSettings: Codable, Equatable, Sendable {
    public var targetLimit: Int
    public var presets: [Int]
    public var appearance: ChargeAppearance

    public init(
        targetLimit: Int = ChargePolicy.defaultLimit,
        presets: [Int] = ChargePolicy.defaultPresets,
        appearance: ChargeAppearance = .system
    ) {
        self.targetLimit = ChargePolicy.limits.contains(targetLimit) ? targetLimit : ChargePolicy.defaultLimit
        self.presets = Self.areValid(presets) ? presets : ChargePolicy.defaultPresets
        self.appearance = appearance
    }

    private enum CodingKeys: String, CodingKey {
        case targetLimit
        case presets
        case appearance
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let targetLimit = (try? container.decode(Int.self, forKey: .targetLimit)) ?? ChargePolicy.defaultLimit
        let presets = (try? container.decode([Int].self, forKey: .presets)) ?? ChargePolicy.defaultPresets
        let appearance = (try? container.decode(ChargeAppearance.self, forKey: .appearance)) ?? .system
        self.init(targetLimit: targetLimit, presets: presets, appearance: appearance)
    }

    private static func areValid(_ presets: [Int]) -> Bool {
        presets.count == ChargePolicy.defaultPresets.count && presets.allSatisfy(ChargePolicy.limits.contains)
    }
}
