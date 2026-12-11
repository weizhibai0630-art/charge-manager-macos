import SwiftUI

struct LimitPresetButtons: View {
    let presets: [Int]
    let systemLimit: Int?
    let isDisabled: Bool
    let supportsLimit: @MainActor (Int) -> Bool
    let apply: @MainActor (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(presets.indices, id: \.self) { index in
                let limit = presets[index]
                let isActive = limit == systemLimit
                let isSupported = supportsLimit(limit)

                Button {
                    apply(limit)
                } label: {
                    HStack(spacing: 5) {
                        if isActive {
                            Image(systemName: "checkmark")
                        } else if !isSupported {
                            Image(systemName: "exclamationmark.circle")
                                .foregroundStyle(.secondary)
                        }
                        Text("\(limit)%")
                            .monospacedDigit()
                    }
                    .fontWeight(isActive ? .semibold : .regular)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .tint(isActive ? Color.accentColor : nil)
                .disabled(isDisabled)
                .accessibilityLabel("预设 \(index + 1)，\(limit)%")
                .accessibilityValue(accessibleState(isActive: isActive, isSupported: isSupported))
                .help(isSupported ? "立即应用 \(limit)%" : "此预设超出当前限充方式支持的档位")
            }
        }
    }

    private func accessibleState(isActive: Bool, isSupported: Bool) -> String {
        if isActive { return "正在使用" }
        if !isSupported { return "当前限充方式不支持此档位" }
        return ""
    }
}
