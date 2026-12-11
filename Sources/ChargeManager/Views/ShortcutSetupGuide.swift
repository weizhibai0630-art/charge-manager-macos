import SwiftUI

struct ShortcutSetupGuide: View {
    let openShortcuts: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("配置充电控制")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("在「快捷指令」App 中新建下列指令。指令名称可选中复制。")
                        .foregroundStyle(.secondary)

                    instructionGroup(name: ShortcutService.setShortcutName) {
                        Text("添加「从输入中获取数字」，将输入设为「快捷指令输入」。")
                        Text("添加「设定电池充电上限」，将百分比设为上一步输出的数字。关闭「设置到明天」选项，然后保存。")
                    }

                    instructionGroup(name: ShortcutService.readShortcutName) {
                        Text("仅当应用无法直接读出系统上限时需要。")
                            .foregroundStyle(.secondary)
                        Text("添加「获取电池电量」，将返回值改为「充电上限」。如果可以直接找到「获取电池充电上限」，也可使用该动作。")
                        Text("添加「停止并输出」，输出上一步的结果。")
                    }

                    Text("保存后返回设置并点击「检查配置」，随后在主窗口试用一个受支持的档位。首次运行时，按系统提示允许快捷指令运行。")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack {
                Button("打开快捷指令") { openShortcuts() }
                    .buttonStyle(.glass)
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500, height: 430)
    }

    private func instructionGroup<Content: View>(name: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name)
                .font(.headline)
                .textSelection(.enabled)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
    }
}
