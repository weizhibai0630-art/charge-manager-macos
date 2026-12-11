import ChargeCore
import SwiftUI

struct MenuBarPanel: View {
    let model: AppModel
    let openMainWindow: @MainActor () -> Void
    let quit: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("快捷预设")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    if let limit = model.systemLimit {
                        Text(model.isSystemLimitPending ? "待生效 \(limit)%" : "当前上限 \(limit)%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                LimitPresetButtons(
                    presets: model.settings.presets,
                    systemLimit: model.isSystemLimitPending ? nil : model.systemLimit,
                    isDisabled: model.isApplying || !model.isControlSupported,
                    supportsLimit: model.supportsLimit,
                    apply: { model.applyLimit($0, trigger: .preset) }
                )
                .controlSize(.small)

                if !model.isControlSupported {
                    Text("当前限充方式不可用，可在设置中查看要求。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                ChargeActionStatus(isApplying: model.isApplying, message: model.statusMessage, isError: model.statusIsError)
                    .lineLimit(3)
            }

            Divider()

            HStack {
                Button {
                    openMainWindow()
                } label: {
                    Label("打开主窗口", systemImage: "macwindow")
                }
                .buttonStyle(.glass)

                Spacer(minLength: 6)

                Button("退出") { quit() }
                    .buttonStyle(.glass)
            }
        }
        .padding(17)
        .frame(width: 300)
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(batteryStateLabel(model.battery))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let percent = model.battery.percentage {
                    Text("\(percent)%")
                        .font(.system(.largeTitle, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .accessibilityLabel("电池电量 \(percent)%")
                } else {
                    Text("电量不可用")
                        .font(.headline)
                }
            }

            Spacer()

            Image(systemName: batteryIconName(model.battery))
                .font(.system(size: 34))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(model.battery.isCharging ? Color.green : Color.secondary)
                .accessibilityHidden(true)
        }
    }
}
