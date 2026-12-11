import AppKit
import ChargeCore
import Foundation
import Observation
import OSLog
import ServiceManagement

@MainActor
@Observable
final class AppModel {
    private(set) var settings: ChargeSettings
    private(set) var battery: BatterySnapshot = .unavailable
    private(set) var systemLimit: Int?
    private(set) var statusMessage: String?
    private(set) var statusIsError = false
    private(set) var isApplying = false
    private(set) var startsAtLogin = false
    private(set) var loginStatusMessage: String?
    private(set) var automaticallyReapplies: Bool
    private(set) var chargeBackend: ChargeBackend
    private(set) var isSystemLimitPending = false

    var isControlSupported: Bool {
        guard battery.percentage != nil else { return false }
        switch chargeBackend {
        case .system: return ShortcutService.supportsSystemChargeLimit
        case .extended: return BattService.supportsPlatform
        }
    }

    var hasConfiguredChargeControl: Bool {
        setupVerified || confirmedLimit != nil
    }

    var lastAppliedLimit: Int? { confirmedLimit }
    var chargeLimitRange: ClosedRange<Int> { chargeBackend.limitRange }
    var chargeLimitStep: Int { chargeBackend.limitStep }

    private var confirmedLimit: Int?
    private var setupVerified = false

    @ObservationIgnored private let power = PowerService()
    @ObservationIgnored private let shortcuts = ShortcutService()
    @ObservationIgnored private let batt = BattService()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let logger = Logger(subsystem: "com.chargemanager.mac", category: "Charging")
    @ObservationIgnored private let clock = ContinuousClock()
    @ObservationIgnored private var nextAutomaticWrite: ContinuousClock.Instant?
    @ObservationIgnored private var monitoring: Task<Void, Never>?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var pendingApply: (limit: Int, trigger: ChargeTrigger)?
    @ObservationIgnored private var pendingConfigurationCheck = false
    @ObservationIgnored private var refreshAfterOperation = false
    @ObservationIgnored private var wakeObservation: (any NSObjectProtocol)?

    private enum Preference {
        static let settings = "charge-settings"
        static let confirmedLimit = "confirmed-charge-limit"
        static let automaticReapply = "automatic-reapply"
        static let backend = "charge-backend"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let backend = defaults.string(forKey: Preference.backend).flatMap(ChargeBackend.init(rawValue:)) ?? .system
        chargeBackend = backend
        let savedSettings = defaults.data(forKey: Preference.settings)
            .flatMap { try? JSONDecoder().decode(ChargeSettings.self, from: $0) }
        let savedLimit = defaults.integer(forKey: Preference.confirmedLimit)
        let lastSavedLimit = backend.supports(savedLimit) ? savedLimit : nil
        confirmedLimit = lastSavedLimit
        var initialSettings = savedSettings ?? ChargeSettings()
        if let lastSavedLimit {
            initialSettings.targetLimit = lastSavedLimit
        }
        settings = initialSettings
        automaticallyReapplies = defaults.object(forKey: Preference.automaticReapply) as? Bool ?? true
    }

    func start() {
        guard monitoring == nil else { return }
        updateBattery()
        updateLoginStatus()
        power.startObserving { [weak self] in self?.powerChanged() }
        wakeObservation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.maintainLimit(trigger: .wake) }
        }
        maintainLimit(trigger: .startup)
        monitoring = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(ChargePolicy.maintenanceInterval))
                } catch {
                    return
                }
                guard let self else { return }
                self.maintainLimit(trigger: .maintenance)
            }
        }
    }

    func stop() {
        monitoring?.cancel()
        monitoring = nil
        pendingApply = nil
        pendingConfigurationCheck = false
        refreshAfterOperation = false
        operation?.cancel()
        power.stopObserving()
        if let wakeObservation {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObservation)
            self.wakeObservation = nil
        }
    }

    func refresh() {
        updateBattery()
        updateLoginStatus()
        readSystemLimit()
    }

    func applyLimit(_ limit: Int, trigger: ChargeTrigger = .manual) {
        guard supportsLimit(limit) else {
            show("无法在当前模式应用 \(limit)%。请从滑杆选择可用档位。", isError: true)
            return
        }
        guard isControlSupported else {
            show(unsupportedMessage, isError: true)
            return
        }
        guard operation == nil else {
            if !isApplying {
                pendingConfigurationCheck = false
                pendingApply = (limit, trigger)
                show("正在准备应用 \(limit)%…")
            }
            return
        }

        isApplying = true
        show("正在应用 \(limit)%…")
        operation = Task {
            defer { finishOperation() }
            do {
                let actual = try await writeLimit(limit)
                setupVerified = true
                confirmedLimit = actual
                defaults.set(actual, forKey: Preference.confirmedLimit)
                settings.targetLimit = actual
                persistSettings()
                nextAutomaticWrite = nil
                show(isSystemLimitPending ? "已保存 \(actual)%，等待 macOS 应用。" : "已确认充电上限为 \(actual)%。")
                record(trigger, limit, .succeeded, message: isSystemLimitPending ? "Pending" : nil)
            } catch is CancellationError {
                return
            } catch {
                nextAutomaticWrite = clock.now.advanced(by: .seconds(300))
                systemLimit = nil
                isSystemLimitPending = false
                show(error.localizedDescription, isError: true)
                record(trigger, limit, .failed, message: error.localizedDescription)
            }
        }
    }

    func checkConfiguration() {
        guard isControlSupported else {
            show(unsupportedMessage, isError: true)
            return
        }
        guard operation == nil else {
            if !isApplying && pendingApply == nil {
                pendingConfigurationCheck = true
                show("正在准备检查限充配置…")
            }
            return
        }
        show("正在检查限充配置…")
        operation = Task {
            defer { finishOperation() }
            do {
                if chargeBackend == .system {
                    try await shortcuts.checkSetup()
                }
                let limit = try await readLimit()
                setupVerified = true
                let detail = isSystemLimitPending ? "正在等待 macOS 应用此上限。" : ""
                show("当前限充配置可以读取，上限为 \(limit)%。\(detail)")
            } catch is CancellationError {
                return
            } catch {
                setupVerified = false
                show(error.localizedDescription, isError: true)
            }
        }
    }

    @discardableResult
    func savePresets(_ presets: [Int]) -> Bool {
        do {
            settings.presets = try ChargePolicy.parsePresets(presets.map { String($0) })
            persistSettings()
            return true
        } catch {
            show(error.localizedDescription, isError: true)
            return false
        }
    }

    func setAppearance(_ appearance: ChargeAppearance) {
        settings.appearance = appearance
        persistSettings()
        updateAppearance()
    }

    func updateAppearance() {
        NSApp.appearance = switch settings.appearance {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    func setAutomaticallyReapplies(_ enabled: Bool) {
        automaticallyReapplies = enabled
        defaults.set(enabled, forKey: Preference.automaticReapply)
        if enabled { maintainLimit(trigger: .maintenance) }
    }

    func supportsLimit(_ limit: Int) -> Bool {
        chargeBackend.supports(limit)
    }

    func setChargeBackend(_ backend: ChargeBackend) {
        guard backend != chargeBackend, !isApplying else { return }
        pendingApply = nil
        pendingConfigurationCheck = false
        operation?.cancel()
        defaults.removeObject(forKey: Preference.confirmedLimit)
        defaults.set(backend.rawValue, forKey: Preference.backend)
        chargeBackend = backend
        confirmedLimit = nil
        setupVerified = false
        systemLimit = nil
        isSystemLimitPending = false
        nextAutomaticWrite = nil
        settings.targetLimit = ChargePolicy.defaultLimit
        persistSettings()
        show("已切换限充模式。请检查当前配置，或选择一个上限。")
        if operation == nil {
            readSystemLimit()
        } else {
            refreshAfterOperation = true
        }
    }

    func setStartsAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        let isRegistered = service.status == .enabled || service.status == .requiresApproval
        do {
            if enabled && !isRegistered {
                try service.register()
            } else if !enabled && isRegistered {
                try service.unregister()
            }
            updateLoginStatus()
        } catch {
            updateLoginStatus()
            loginStatusMessage = "无法更新登录启动。\(error.localizedDescription)"
        }
    }

    func updateLoginStatus() {
        let status = SMAppService.mainApp.status
        startsAtLogin = status == .enabled || status == .requiresApproval
        loginStatusMessage = status == .requiresApproval ? "请在系统设置的“登录项与扩展”中允许此应用。" : nil
    }

    func openBatterySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    func openShortcuts() {
        if let url = URL(string: "shortcuts://") {
            NSWorkspace.shared.open(url)
        }
    }

    private func updateBattery() {
        battery = power.snapshot()
    }

    private func powerChanged() {
        let previousSource = battery.powerSource
        updateBattery()
        if battery.powerSource != previousSource { maintainLimit(trigger: .powerChange) }
    }

    private func readSystemLimit() {
        guard isControlSupported, operation == nil else { return }
        operation = Task {
            defer { finishOperation() }
            _ = try? await readLimit()
        }
    }

    private func maintainLimit(trigger: ChargeTrigger) {
        updateBattery()
        guard isControlSupported, operation == nil else { return }
        operation = Task {
            defer { finishOperation() }
            let observedLimit = try? await readLimit()
            guard let observedLimit,
                  let target = confirmedLimit,
                  observedLimit != target, !isSystemLimitPending,
                  pendingApply == nil, !pendingConfigurationCheck,
                  chargeBackend != .system || battery.powerSource == .external,
                  canAutomaticallyWrite else { return }
            isApplying = true
            do {
                _ = try await writeLimit(target)
                nextAutomaticWrite = nil
                show(isSystemLimitPending ? "已重新保存 \(target)%，等待 macOS 应用。" : "已恢复充电上限为 \(target)%。")
                record(trigger, target, .succeeded, message: isSystemLimitPending ? "Pending" : nil)
            } catch is CancellationError {
                return
            } catch {
                systemLimit = nil
                isSystemLimitPending = false
                nextAutomaticWrite = clock.now.advanced(by: .seconds(300))
                show("自动恢复上限失败。\(error.localizedDescription)", isError: true)
                record(trigger, target, .failed, message: error.localizedDescription)
            }
        }
    }

    private var canAutomaticallyWrite: Bool {
        automaticallyReapplies && (nextAutomaticWrite.map { clock.now >= $0 } ?? true)
    }

    private var unsupportedMessage: String {
        switch chargeBackend {
        case .system: "系统限充需要配备 Apple 芯片和内建电池的 Mac，以及 macOS 26.4 或更新版本。"
        case .extended: "扩展限充需要配备 Apple 芯片和内建电池的 Mac。"
        }
    }

    private func readLimit() async throws -> Int {
        let backend = chargeBackend
        let wasPending = isSystemLimitPending
        do {
            let limit: Int
            switch backend {
            case .system: limit = try await shortcuts.readLimit()
            case .extended: limit = try await batt.readLimit()
            }
            try Task.checkCancellation()
            isSystemLimitPending = backend == .extended && batt.isRegistrationPending
            systemLimit = limit
            if wasPending && !isSystemLimitPending && limit == confirmedLimit && !statusIsError {
                show("已确认充电上限为 \(limit)%。")
            }
            return limit
        } catch {
            try Task.checkCancellation()
            systemLimit = nil
            isSystemLimitPending = false
            throw error
        }
    }

    private func writeLimit(_ limit: Int) async throws -> Int {
        let backend = chargeBackend
        let actual: Int
        switch backend {
        case .system:
            if let battLimit = try? await batt.readLimit(), battLimit < 100 {
                throw ControlConflict.activeBattLimit(battLimit)
            }
            try Task.checkCancellation()
            actual = try await shortcuts.setLimit(limit)
        case .extended:
            actual = try await batt.setLimit(limit)
        }
        try Task.checkCancellation()
        isSystemLimitPending = backend == .extended && batt.isRegistrationPending
        systemLimit = actual
        return actual
    }

    private func finishOperation() {
        isApplying = false
        operation = nil
        updateBattery()
        if let pendingApply {
            self.pendingApply = nil
            refreshAfterOperation = false
            applyLimit(pendingApply.limit, trigger: pendingApply.trigger)
        } else if pendingConfigurationCheck {
            pendingConfigurationCheck = false
            refreshAfterOperation = false
            checkConfiguration()
        } else if refreshAfterOperation {
            refreshAfterOperation = false
            readSystemLimit()
        }
    }

    private func persistSettings() {
        do {
            defaults.set(try JSONEncoder().encode(settings), forKey: Preference.settings)
        } catch {
            logger.error("Settings encoding failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func show(_ message: String, isError: Bool = false) {
        statusMessage = message
        statusIsError = isError
    }

    private func record(_ trigger: ChargeTrigger, _ limit: Int, _ result: ChargeLogResult, message: String? = nil) {
        switch result {
        case .succeeded:
            logger.notice("Saved \(limit)% (\(trigger.rawValue, privacy: .public)) \(message ?? "", privacy: .public)")
        case .failed:
            logger.error("Failed to confirm \(limit)% (\(trigger.rawValue, privacy: .public)): \(message ?? "", privacy: .private)")
        }
    }

    private enum ControlConflict: LocalizedError {
        case activeBattLimit(Int)

        var errorDescription: String? {
            switch self {
            case .activeBattLimit(let limit):
                "batt 仍在维持 \(limit)% 的上限。请先在扩展模式应用 100%，再使用系统限充。"
            }
        }
    }
}
