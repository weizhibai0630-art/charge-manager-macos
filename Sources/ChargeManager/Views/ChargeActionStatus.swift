import SwiftUI

struct ChargeActionStatus: View {
    let isApplying: Bool
    let message: String?
    let isError: Bool

    var body: some View {
        if isApplying {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityHidden(true)
                Text("正在处理充电上限…")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        } else if let message {
            Label(message, systemImage: isError ? "exclamationmark.circle" : "info.circle")
                .font(.callout)
                .foregroundStyle(isError ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
