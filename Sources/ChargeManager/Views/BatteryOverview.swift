import ChargeCore
import SwiftUI

func batteryIconName(_ battery: BatterySnapshot) -> String {
    if battery.isCharging {
        return "battery.100percent.bolt"
    }

    guard let percent = battery.percentage else {
        return "battery.0percent"
    }

    switch percent {
    case 88...100: return "battery.100percent"
    case 63..<88: return "battery.75percent"
    case 38..<63: return "battery.50percent"
    case 13..<38: return "battery.25percent"
    default: return "battery.0percent"
    }
}

func batteryStateLabel(_ battery: BatterySnapshot) -> String {
    if battery.isCharging {
        return "正在充电"
    }

    switch battery.powerSource {
    case .external: return "已接通电源"
    case .battery: return "使用电池"
    case .unknown: return "电源状态未知"
    }
}

struct BatteryOverview: View {
    let battery: BatterySnapshot
    let systemLimit: Int?
    let isLimitPending: Bool

    private var batteryColor: Color {
        if battery.isCharging { return .green }
        if let percent = battery.percentage, percent <= 20 { return .orange }
        return .accentColor
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("电池电量")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)

                    if let percent = battery.percentage {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(percent, format: .number.grouping(.never))
                                .font(.system(size: 53, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("%")
                                .font(.title2.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("电池电量 \(percent)%")
                    } else {
                        Text("不可用")
                            .font(.title2.weight(.medium))
                    }
                }

                Spacer(minLength: 16)

                Image(systemName: batteryIconName(battery))
                    .font(.system(size: 66, weight: .regular))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(batteryColor)
                    .accessibilityHidden(true)
            }

            if let percent = battery.percentage {
                ProgressView(value: Double(percent), total: 100)
                    .tint(batteryColor)
                    .accessibilityHidden(true)
            }

            HStack {
                Label(batteryStateLabel(battery), systemImage: powerIconName)
                Spacer(minLength: 12)
                if let systemLimit {
                    Label(
                        isLimitPending ? "待生效 \(systemLimit)%" : "当前上限 \(systemLimit)%",
                        systemImage: isLimitPending ? "clock" : "gauge.with.needle"
                    )
                    .monospacedDigit()
                } else {
                    Label("当前上限未读取", systemImage: "gauge.with.needle")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(22)
        .background {
            RoundedRectangle(cornerRadius: 23)
                .fill(Color.primary.opacity(0.04))
                .overlay {
                    RoundedRectangle(cornerRadius: 23)
                        .fill(RadialGradient(
                            colors: [batteryColor.opacity(0.15), .clear],
                            center: .trailing,
                            startRadius: 0,
                            endRadius: 285
                        ))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 23)
                        .strokeBorder(.quaternary, lineWidth: 1)
                }
        }
        .accessibilityElement(children: .contain)
    }

    private var powerIconName: String {
        switch battery.powerSource {
        case .external: return "powerplug"
        case .battery: return "battery.50percent"
        case .unknown: return "questionmark.circle"
        }
    }
}
