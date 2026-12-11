import ChargeCore
import SwiftUI

struct MainWindowView: View {
    let model: AppModel
    @State private var draft: Double? = nil

    private var pendingLimit: Int {
        if let draft, model.supportsLimit(Int(draft)) {
            return Int(draft)
        }
        let saved = model.settings.targetLimit
        return model.supportsLimit(saved) ? saved : ChargePolicy.defaultLimit
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                BatteryOverview(
                    battery: model.battery,
                    systemLimit: model.systemLimit,
                    isLimitPending: model.isSystemLimitPending
                )

                limitControls

                Divider()

                VStack(alignment: .leading, spacing: 10) {
                    Text("快捷预设")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    LimitPresetButtons(
                        presets: model.settings.presets,
                        systemLimit: model.isSystemLimitPending ? nil : model.systemLimit,
                        isDisabled: model.isApplying || !model.isControlSupported,
                        supportsLimit: model.supportsLimit,
                        apply: applyPreset
                    )
                    PresetEditor(presets: model.settings.presets, onSave: model.savePresets)
                }
            }
            .frame(maxWidth: 610)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .frame(minWidth: 478, minHeight: 520)
        .toolbar {
            ToolbarItem {
                Button {
                    model.refresh()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .help("刷新电池信息和当前上限")
                .disabled(model.isApplying)
            }
            ToolbarItem {
                SettingsLink {
                    Label("设置", systemImage: "gearshape")
                }
                .help("打开充电管理设置")
            }
        }
        .onChange(of: model.settings.targetLimit) { _, _ in draft = nil }
        .onChange(of: model.chargeBackend) { _, _ in draft = nil }
    }

    private var limitControls: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("充电上限")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(pendingLimit)%")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .accessibilityHidden(true)
            }

            HStack(spacing: 14) {
                limitSlider

                Button("应用上限") { model.applyLimit(pendingLimit) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.isApplying)
            }
            .disabled(!model.isControlSupported)

            Text(limitDescription)
                .font(.callout)
                .foregroundStyle(.secondary)

            if let lastAppliedLimit = model.lastAppliedLimit {
                Text("已保存目标 \(lastAppliedLimit)%")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if !model.hasConfiguredChargeControl || !model.isControlSupported {
                SettingsLink {
                    Label(
                        model.isControlSupported ? "在设置中配置充电控制" : "查看限充方式",
                        systemImage: "gearshape"
                    )
                }
                .buttonStyle(.link)
            }

            ChargeActionStatus(isApplying: model.isApplying, message: model.statusMessage, isError: model.statusIsError)
        }
    }

    private var limitSlider: some View {
        let range = model.chargeLimitRange
        let tickInterval = model.chargeLimitStep == 1 ? 10 : model.chargeLimitStep
        return Slider(
            value: Binding(get: { Double(pendingLimit) }, set: { draft = $0 }),
            in: Double(range.lowerBound)...Double(range.upperBound),
            step: Double(model.chargeLimitStep),
            label: { Text("目标充电上限") },
            minimumValueLabel: { Text("\(range.lowerBound)%").foregroundStyle(.secondary) },
            maximumValueLabel: { Text("\(range.upperBound)%").foregroundStyle(.secondary) },
            tick: { value in Int(value).isMultiple(of: tickInterval) ? SliderTick(value) : nil }
        )
        .accessibilityLabel("目标充电上限")
        .accessibilityValue("\(pendingLimit)%")
    }

    private var limitDescription: String {
        switch (model.chargeBackend, model.isControlSupported) {
        case (.system, true):
            "系统限充支持 80%、85%、90%、95%、100%。"
        case (.system, false):
            "系统限充需要配备 Apple 芯片且运行 macOS 26.4 或更高版本的 MacBook。"
        case (.extended, true):
            "扩展限充支持 40%–100%，每次调节 1%。"
        case (.extended, false):
            "扩展限充需要支持 batt 的 Apple 芯片 MacBook。"
        }
    }

    private func applyPreset(_ limit: Int) {
        if model.supportsLimit(limit) {
            draft = Double(limit)
        }
        model.applyLimit(limit, trigger: .preset)
    }
}
