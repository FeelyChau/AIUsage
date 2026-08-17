import SwiftUI
import QuotaBackend

// MARK: - Provider Section
// 菜单栏中一个服务商分组：标题行（provider icon + 名称 + 数量徽章 + channel 标签）
// 紧接该组所有账号行（MenuBarAccountRow）。背景与卡片同色但更轻，
// 通过左侧 3px 强调色边线连接上下卡片，形成"分组"视觉。

struct MenuBarProviderSection: View {
    let group: ProviderAccountGroup
    @Binding var activationMessage: String?
    @Binding var activationSuccess: Bool
    @EnvironmentObject var appState: AppState

    private var accentColor: Color {
        MenuBarTheme.accent(for: group.providerId)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader
                .padding(.horizontal, MenuBarTheme.space2)
                .padding(.top, MenuBarTheme.space2)
                .padding(.bottom, MenuBarTheme.space2)

            VStack(spacing: MenuBarTheme.space2) {
                ForEach(group.accounts) { entry in
                    MenuBarAccountRow(
                        entry: entry,
                        providerId: group.providerId,
                        accentColor: accentColor,
                        activationMessage: $activationMessage,
                        activationSuccess: $activationSuccess
                    )
                    .environmentObject(appState)
                }
            }
        }
    }

    private var sectionHeader: some View {
        HStack(spacing: MenuBarTheme.space2) {
            Rectangle()
                .fill(accentColor)
                .frame(width: 3, height: 12)
                .clipShape(Capsule(style: .continuous))

            ProviderIconView(group.providerId, size: 14)

            Text(group.title)
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(MenuBarTheme.textPrimary)

            if group.accounts.count > 1 {
                Text("\(group.accounts.count)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(MenuBarTheme.textTertiary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(MenuBarTheme.bgPill)
                    .clipShape(Capsule(style: .continuous))
            }

            Spacer(minLength: 0)

            if let channel = group.channel {
                Text(channel.uppercased())
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .tracking(0.5)
                    .foregroundStyle(MenuBarTheme.textTertiary)
            }
        }
    }
}
