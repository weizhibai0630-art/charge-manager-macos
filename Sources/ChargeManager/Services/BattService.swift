import ChargeCore
import Darwin
import Foundation

@MainActor
final class BattService {
    private static let executablePaths = ["/opt/homebrew/bin/batt", "/usr/local/bin/batt"]
    private(set) var isRegistrationPending = false

    static var supportsPlatform: Bool {
        #if arch(arm64)
        true
        #else
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0 && translated == 1
        #endif
    }

    func readLimit() async throws -> Int {
        try await readStatus(using: executablePath()).configuration.upperLimitPercent
    }

    @discardableResult
    func setLimit(_ limit: Int) async throws -> Int {
        guard ChargePolicy.limits.contains(limit) else { throw Failure.invalidLimit(limit) }
        let path = try executablePath()
        let before = try await readStatus(using: path)
        let supported = before.compatibility.supportedLimits ?? []
        guard limit == 100 || supported.isEmpty || supported.contains(limit) else {
            throw Failure.unsupportedLimit(limit, supported)
        }
        if before.configuration.upperLimitPercent == limit { return limit }

        _ = try await ChargeCommand.run(
            path,
            arguments: ["limit", String(limit)],
            operation: "设置 batt 充电上限",
            timeout: .seconds(15)
        )

        let after = try await readStatus(using: path)
        let actual = after.configuration.upperLimitPercent
        guard actual == limit else { throw Failure.verificationMismatch(requested: limit, actual: actual) }
        return actual
    }

    private func executablePath() throws -> String {
        guard Self.supportsPlatform else { throw Failure.unsupportedPlatform }
        guard let path = Self.executablePaths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            throw Failure.executableMissing
        }
        return path
    }

    private func readStatus(using path: String) async throws -> Status {
        let output = try await ChargeCommand.run(
            path,
            arguments: ["status", "--json"],
            operation: "读取 batt 守护进程状态",
            timeout: .seconds(5)
        )
        guard let status = try? JSONDecoder().decode(Status.self, from: Data(output.utf8)),
              (10...100).contains(status.configuration.upperLimitPercent),
              status.configuration.enabled == (status.configuration.upperLimitPercent < 100)
        else {
            throw Failure.invalidStatus
        }
        guard status.compatibility.chargingControl else { throw Failure.unsupportedHardware }
        isRegistrationPending = status.charging.chargeLimitPending == true
        return status
    }

    private struct Status: Decodable {
        let charging: Charging
        let configuration: Configuration
        let compatibility: Compatibility

        struct Charging: Decodable {
            let chargeLimitPending: Bool?
        }

        struct Configuration: Decodable {
            let enabled: Bool
            let upperLimitPercent: Int
        }

        struct Compatibility: Decodable {
            let chargingControl: Bool
            let supportedLimits: [Int]?
        }
    }

    private enum Failure: LocalizedError {
        case unsupportedPlatform
        case executableMissing
        case invalidStatus
        case unsupportedHardware
        case invalidLimit(Int)
        case unsupportedLimit(Int, [Int])
        case verificationMismatch(requested: Int, actual: Int)

        var errorDescription: String? {
            switch self {
            case .unsupportedPlatform:
                "batt 需要搭载 Apple 芯片的 Mac 笔记本。"
            case .executableMissing:
                "未找到 batt。请先安装 batt 并启动允许普通用户访问的守护进程。"
            case .invalidStatus:
                "无法验证 batt 的充电上限。请检查 CLI 和守护进程是否已更新到 0.10.0 或更新版本。"
            case .unsupportedHardware:
                "batt 在这台 Mac 的当前系统和固件上无法控制充电。"
            case let .invalidLimit(limit):
                "\(limit)% 超出此应用的 40% 到 100% 充电上限范围。"
            case let .unsupportedLimit(limit, supported):
                "batt 在这台 Mac 上无法设置 \(limit)%。当前支持 \(supported.map { "\($0)%" }.joined(separator: "、"))。"
            case let .verificationMismatch(requested, actual):
                "未确认 \(requested)% 的充电上限。batt 当前报告 \(actual)%。"
            }
        }
    }
}
