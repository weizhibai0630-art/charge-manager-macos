import ChargeCore
import Foundation
import SwiftUI

struct PresetEditor: View {
    let presets: [Int]
    let onSave: @MainActor ([Int]) -> Bool

    @State private var isExpanded = false
    @State private var fields: [String]
    @State private var error: String?
    @State private var didSave = false

    init(presets: [Int], onSave: @escaping @MainActor ([Int]) -> Bool) {
        self.presets = presets
        self.onSave = onSave
        _fields = State(initialValue: presets.map(String.init))
    }

    var body: some View {
        DisclosureGroup("编辑三档预设", isExpanded: $isExpanded) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .bottom, spacing: 12) {
                    ForEach(fields.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("预设 \(index + 1)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("预设 \(index + 1)", text: field(at: index))
                                .textFieldStyle(.roundedBorder)
                                .monospacedDigit()
                                .labelsHidden()
                                .accessibilityLabel("预设 \(index + 1) 百分比")
                        }
                        .frame(width: 72)
                    }
                    Spacer(minLength: 8)
                    Button("保存预设") { save() }
                        .buttonStyle(.glass)
                }

                Text(message)
                    .font(.callout)
                    .foregroundStyle(error == nil ? Color.secondary : Color.orange)
            }
            .padding(.top, 8)
            .onSubmit { save() }
        }
        .padding(.vertical, 5)
        .onChange(of: presets) { _, newPresets in
            fields = newPresets.map(String.init)
        }
    }

    private var message: String {
        if let error { return error }
        if didSave { return "预设已保存并同步到菜单栏。" }
        return "预设可保存 40–100 的整数。应用时需符合当前限充方式支持的档位。"
    }

    private func field(at index: Int) -> Binding<String> {
        Binding(get: { fields[index] }, set: {
            fields[index] = $0
            error = nil
            didSave = false
        })
    }

    private func save() {
        do {
            didSave = onSave(try ChargePolicy.parsePresets(fields))
        } catch {
            self.error = error.localizedDescription
        }
    }
}
