import AppKit
import ChargeCore
import Darwin
import Foundation

@MainActor
final class ShortcutService {
    static let setShortcutName = "充电管理·设置上限"
    static let readShortcutName = "充电管理·读取上限"

    private var isSettingLimit = false

    static var supportsSystemChargeLimit: Bool {
        guard #available(macOS 26.4, *) else { return false }

        #if arch(arm64)
        return true
        #else
        var translated: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &translated, &size, nil, 0) == 0
            && translated == 1
        #endif
    }

    func checkSetup() async throws {
        try ensureSupportedSystem()
        try await checkSettingShortcut()
        _ = try await readLimit()
    }

    func readLimit() async throws -> Int {
        try ensureSupportedSystem()
        var disconnectedWithoutActiveLimit = false

        do {
            let output = try await ChargeCommand.run(
                "/usr/bin/pmset",
                arguments: ["-g", "battlimit"],
                operation: "读取系统充电上限",
                timeout: .seconds(2),
                locale: "C"
            )
            switch Self.parseSystemLimit(output) {
            case .manual(let value):
                return value
            case .noManualLimit:
                if PowerService().snapshot().powerSource == .external {
                    return 100
                }
                disconnectedWithoutActiveLimit = true
            case nil:
                break
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // Some system versions may not expose the setting through pmset.
        }

        do {
            return try await readShortcutLimit()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            if disconnectedWithoutActiveLimit {
                throw Failure.readbackNeedsPowerOrShortcut(Self.readShortcutName)
            }
            throw error
        }
    }

    private func readShortcutLimit() async throws -> Int {
        let output = try await ChargeCommand.run(
            "/usr/bin/shortcuts",
            arguments: ["run", Self.readShortcutName, "--output-type", "public.utf8-plain-text"],
            operation: "运行“\(Self.readShortcutName)”",
            timeout: .seconds(5),
            exportsShortcutResult: true
        )
        guard let limit = Self.parsePercentage(output) else {
            throw Failure.invalidReadback(Self.readShortcutName)
        }
        return limit
    }

    @discardableResult
    func setLimit(_ limit: Int) async throws -> Int {
        try ensureSupportedSystem()
        guard ChargePolicy.supportsNativeLimit(limit) else {
            throw Failure.unsupportedLimit(limit)
        }
        guard !isSettingLimit else { throw Failure.settingInProgress }
        isSettingLimit = true
        defer { isSettingLimit = false }

        let originalLimit = try await readLimit()
        try await checkSettingShortcut()
        if originalLimit == limit {
            return limit
        }
        try Task.checkCancellation()

        var shortcutURL = URLComponents()
        shortcutURL.scheme = "shortcuts"
        shortcutURL.host = "run-shortcut"
        shortcutURL.queryItems = [
            URLQueryItem(name: "name", value: Self.setShortcutName),
            URLQueryItem(name: "input", value: "text"),
            URLQueryItem(name: "text", value: String(limit)),
        ]
        guard let url = shortcutURL.url else {
            throw Failure.couldNotOpenShortcut(Self.setShortcutName, "")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        do {
            // Only wait for Launch Services here. The time-bounded readback below
            // independently confirms that the shortcut applied the requested value.
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                NSWorkspace.shared.open(url, configuration: configuration) { _, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        } catch {
            throw Failure.couldNotOpenShortcut(Self.setShortcutName, error.localizedDescription)
        }

        let deadline = ContinuousClock.now + .seconds(10)
        let delays: [Duration] = [.milliseconds(250), .milliseconds(500), .seconds(1), .seconds(2), .seconds(4)]
        var observed = originalLimit
        var lastReadError: Error?
        for delay in delays {
            guard ContinuousClock.now < deadline else { break }
            try await Task.sleep(for: delay)
            do {
                observed = try await readLimit()
                lastReadError = nil
                if observed == limit {
                    return limit
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastReadError = error
            }
        }

        // macOS may delay registering a new policy while charging.
        // The read shortcut can confirm the configured target before registration.
        if (try? await readShortcutLimit()) == limit {
            return limit
        }
        try Task.checkCancellation()
        if let lastReadError {
            throw Failure.verificationUnavailable(limit, lastReadError.localizedDescription)
        }
        throw Failure.verificationMismatch(limit, observed)
    }

    private func ensureSupportedSystem() throws {
        guard Self.supportsSystemChargeLimit else { throw Failure.unsupportedSystem }
    }

    private func checkSettingShortcut() async throws {
        let output = try await ChargeCommand.run(
            "/usr/bin/shortcuts",
            arguments: ["list"],
            operation: "检查快捷指令",
            timeout: .seconds(5)
        )
        guard output.split(whereSeparator: \.isNewline).contains(Substring(Self.setShortcutName)) else {
            throw Failure.shortcutMissing(Self.setShortcutName)
        }
    }

    private enum SystemLimitReading {
        case manual(Int)
        case noManualLimit
    }

    private static func parseSystemLimit(_ output: String) -> SystemLimitReading? {
        let text = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == "No battery level limits set" {
            return .noManualLimit
        }

        let heading = "Battery level limits:"
        guard text.hasPrefix(heading),
              let records = try? PropertyListSerialization.propertyList(
                  from: Data(text.dropFirst(heading.count).utf8),
                  options: [],
                  format: nil
              ) as? [[String: String]]
        else {
            return nil
        }

        var manualLimits = Set<Int>()
        for record in records {
            guard let reason = record["chargeSocLimitReason"] else { return nil }
            guard reason == "manualChargeLimit" else { continue }

            switch record["Terminated"]?.lowercased() {
            case "1", "yes", "true":
                continue
            case nil, "0", "no", "false":
                break
            default:
                return nil
            }

            guard let value = record["chargeSocLimitSoc"],
                  let limit = parsePercentage(value)
            else {
                return nil
            }
            manualLimits.insert(limit)
        }

        guard manualLimits.count <= 1 else { return nil }
        return manualLimits.first.map(SystemLimitReading.manual) ?? .noManualLimit
    }

    private static func parsePercentage(_ output: String) -> Int? {
        var value = output.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasSuffix("%") || value.hasSuffix("％") {
            value.removeLast()
            value = value.trimmingCharacters(in: .whitespaces)
        }
        guard let limit = Int(value), (1...100).contains(limit) else { return nil }
        return limit
    }

    enum Failure: LocalizedError {
        case unsupportedSystem
        case unsupportedLimit(Int)
        case settingInProgress
        case shortcutMissing(String)
        case couldNotOpenShortcut(String, String)
        case invalidReadback(String)
        case readbackNeedsPowerOrShortcut(String)
        case verificationUnavailable(Int, String)
        case verificationMismatch(Int, Int)

        var errorDescription: String? {
            switch self {
            case .unsupportedSystem:
                "系统充电上限需要搭载 Apple 芯片并运行 macOS 26.4 或更新版本的 Mac 笔记本。"
            case let .unsupportedLimit(limit):
                "macOS 无法设置 \(limit)% 的充电上限。可设置 80%、85%、90%、95% 或 100%。"
            case .settingInProgress:
                "正在设置充电上限，请稍后重试。"
            case let .shortcutMissing(name):
                "未找到“\(name)”。请在快捷指令 App 中完成配置。"
            case let .couldNotOpenShortcut(name, detail):
                detail.isEmpty ? "无法启动“\(name)”。请检查快捷指令配置。" : "无法启动“\(name)”。\(detail)"
            case let .invalidReadback(name):
                "“\(name)”没有输出有效百分比。请检查它是否只输出系统充电上限。"
            case let .readbackNeedsPowerOrShortcut(name):
                "请连接电源以确认系统充电上限，或配置“\(name)”快捷指令。"
            case let .verificationUnavailable(requested, detail):
                "无法确认 \(requested)% 的充电上限。\(detail)"
            case let .verificationMismatch(requested, actual):
                "系统仍报告 \(actual)% 的充电上限。请确认快捷指令可以将其设置为 \(requested)%。"
            }
        }
    }
}

enum ChargeCommand {
    @concurrent
    static func run(
        _ executablePath: String,
        arguments: [String],
        operation: String,
        timeout: Duration,
        locale: String? = nil,
        exportsShortcutResult: Bool = false
    ) async throws -> String {
        try Task.checkCancellation()
        let fileManager = FileManager.default
        let workingDirectory = fileManager.temporaryDirectory.appendingPathComponent(
            "ChargeManager-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(
            at: workingDirectory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? fileManager.removeItem(at: workingDirectory) }

        let outputURL = workingDirectory.appendingPathComponent("stdout")
        let errorURL = workingDirectory.appendingPathComponent("stderr")
        let shortcutResultURL = workingDirectory.appendingPathComponent("result.txt")
        try Data().write(to: outputURL)
        try Data().write(to: errorURL)
        let output = try FileHandle(forWritingTo: outputURL)
        defer { try? output.close() }
        let errors = try FileHandle(forWritingTo: errorURL)
        defer { try? errors.close() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        if exportsShortcutResult {
            process.arguments?.append(contentsOf: ["--output-path", shortcutResultURL.path])
        }
        if let locale {
            var environment = ProcessInfo.processInfo.environment
            environment["LC_ALL"] = locale
            process.environment = environment
        }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = errors

        do {
            try process.run()
        } catch {
            throw Failure.commandLaunchFailed(operation, error.localizedDescription)
        }

        let deadline = ContinuousClock.now + timeout
        do {
            while process.isRunning {
                guard ContinuousClock.now < deadline else { throw Failure.commandTimedOut(operation) }
                try await Task.sleep(for: .milliseconds(50))
            }
        } catch {
            if process.isRunning {
                process.terminate()
            }
            throw error
        }
        try Task.checkCancellation()

        if process.terminationStatus != 0 {
            let details = (try? String(contentsOf: errorURL, encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw Failure.commandFailed(operation, process.terminationStatus, String(details.prefix(240)))
        }

        if exportsShortcutResult, fileManager.fileExists(atPath: shortcutResultURL.path) {
            return try String(contentsOf: shortcutResultURL, encoding: .utf8)
        }
        return try String(contentsOf: outputURL, encoding: .utf8)
    }

    private enum Failure: LocalizedError {
        case commandLaunchFailed(String, String)
        case commandTimedOut(String)
        case commandFailed(String, Int32, String)

        var errorDescription: String? {
            switch self {
            case let .commandLaunchFailed(operation, detail):
                return "无法\(operation)。\(detail)"
            case let .commandTimedOut(operation):
                return "\(operation)超时。"
            case let .commandFailed(operation, status, detail):
                let message = "\(operation)失败（退出码 \(status)）。"
                return detail.isEmpty ? message : message + detail
            }
        }
    }
}
