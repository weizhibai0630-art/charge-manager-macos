import ChargeCore
import Foundation
import SwiftUI

struct SettingsView: View {
    let model: AppModel

    @State private var showsShortcutGuide = false

    var body: some View {
        Form {
            Section("通用") {
                Picker("外观", selection: Binding(
                    get: { model.settings.appearance },
                    set: { model.setAppearance($0) }
                )) {
                    Text("跟随系统").tag(ChargeAppearance.system)
                    Text("浅色").tag(ChargeAppearance.light)
                    Text("深色").tag(ChargeAppearance.dark)
                }

                Toggle("登录时在菜单栏启动", isOn: Binding(
                    get: { model.startsAtLogin },
                    set: { model.setStartsAtLogin($0) }
                ))

                if let message = model.loginStatusMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section("充电控制") {
                Picker("限充方式", selection: Binding(
                    get: { model.chargeBackend },
                    set: { model.setChargeBackend($0) }
                )) {
                    Text("系统限充").tag(ChargeBackend.system)
                    Text("扩展限充").tag(ChargeBackend.extended)
                }
                .disabled(model.isApplying)

                Text(backendDescription)
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Toggle("持续维持已应用的上限", isOn: Binding(
                    get: { model.automaticallyReapplies },
                    set: { model.setAutomaticallyReapplies($0) }
                ))
                .disabled(!model.isControlSupported)

                Text("首次成功应用后，应用会在后台检查当前上限。关闭此选项可自行调整。")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                if model.isControlSupported {
                    Label(
                        configurationSummary,
                        systemImage: model.hasConfiguredChargeControl ? "checkmark.circle" : "info.circle"
                    )
                    .foregroundStyle(.secondary)

                    HStack {
                        if model.chargeBackend == .system {
                            Button("配置指南…") { showsShortcutGuide = true }
                                .buttonStyle(.glassProminent)
                        } else if let url = URL(string: "https://charlie0129.github.io/batt/installation/") {
                            Link("batt 安装说明", destination: url)
                        }

                        Button("检查配置") { model.checkConfiguration() }
                            .buttonStyle(.glass)
                            .disabled(model.isApplying)
                    }

                    ChargeActionStatus(isApplying: model.isApplying, message: model.statusMessage, isError: model.statusIsError)
                } else {
                    Text("当前设备不支持所选的限充方式。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Button("打开系统电池设置", action: { model.openBatterySettings() })
                    .buttonStyle(.link)
            }
        }
        .formStyle(.grouped)
        .frame(width: 510, height: 516)
        .sheet(isPresented: $showsShortcutGuide) {
            ShortcutSetupGuide(openShortcuts: model.openShortcuts)
        }
    }

    private var backendDescription: String {
        switch model.chargeBackend {
        case .system:
            "通过 Apple 快捷指令设置 80%–100% 的五个档位。需要配备 Apple 芯片且运行 macOS 26.4 或更高版本的 MacBook。"
        case .extended:
            "兼容机型安装并授权 batt 0.10.0 或更高版本后，可在 40%–100% 之间按 1% 调节。切换限充方式前，请先把原方式设为 100%。"
        }
    }

    private var configurationSummary: String {
        switch (model.chargeBackend, model.hasConfiguredChargeControl) {
        case (.system, true): model.systemLimit == nil ? "已配置过快捷指令，当前上限暂不可读" : "已找到快捷指令，当前上限可读取"
        case (.system, false): "需要配置充电控制快捷指令"
        case (.extended, true): model.systemLimit == nil ? "已配置过 batt，当前上限暂不可读" : "已找到 batt，当前上限可读取"
        case (.extended, false): "需要安装 batt 并允许本机应用访问"
        }
    }
}
