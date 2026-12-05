import SwiftUI

struct MenuBarEmptySelectionView: View {
    var body: some View {
        VStack(spacing: 4) {
            Label("尚未选择模型", systemImage: "checklist.unchecked")
                .font(.headline)

            Text("请在设置中选择要显示的模型配置。")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 8)
    }
}
