import SwiftUI

let MusePluginVersion = "0.1.11"

struct MuseSettingsItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String?
    let action: (() -> Void)?
}

@MainActor
struct MuseSettingsView: View {
    let onClose: () -> Void

    @State private var showBackup = false

    private var accountItems: [MuseSettingsItem] {
        [
            MuseSettingsItem(
                id: "backup",
                icon: "externaldrive.fill",
                title: "备份与恢复",
                subtitle: "导出或导入账号与 Cookie",
                action: { showBackup = true }
            )
        ]
    }

    private var upcomingItems: [MuseSettingsItem] {
        [
            MuseSettingsItem(id: "appearance", icon: "circle.lefthalf.filled", title: "外观主题", subtitle: "跟随系统、浅色或深色", action: nil),
            MuseSettingsItem(id: "language", icon: "globe", title: "界面语言", subtitle: "跟随系统、简体中文或 English", action: nil),
            MuseSettingsItem(id: "auto-approve", icon: "checkmark.shield.fill", title: "自动审批助手", subtitle: "按等级自动处理 Muse 权限弹窗", action: nil),
            MuseSettingsItem(id: "shared-space", icon: "square.stack.3d.up.fill", title: "本地共享区", subtitle: "跨账号汇总文件与笔记", action: nil)
        ]
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(accountItems) { item in
                        settingsRow(item)
                    }
                } header: {
                    Text("账号")
                }

                Section {
                    ForEach(upcomingItems) { item in
                        settingsRow(item)
                    }
                } header: {
                    Text("即将加入")
                } footer: {
                    Text("这些功能会在后续版本接入；当前版本只保留已经可用的设置。")
                }

                Section {
                    HStack {
                        Text("Muse Launcher")
                            .font(.system(size: 13))
                            .foregroundColor(Color(MuseTheme.textPrimary))
                        Spacer()
                        Text("v\(MusePluginVersion)")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundColor(Color(MuseTheme.textMuted))
                    }
                } header: {
                    Text("关于")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        MuseHaptics.tap()
                        onClose()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showBackup) {
            MuseBackupView(onClose: { showBackup = false })
        }
    }

    @ViewBuilder
    private func settingsRow(_ item: MuseSettingsItem) -> some View {
        if let action = item.action {
            Button {
                action()
            } label: {
                settingsRowLabel(item, enabled: true)
            }
            .buttonStyle(MusePressRowStyle())
        } else {
            settingsRowLabel(item, enabled: false)
        }
    }

    private func settingsRowLabel(_ item: MuseSettingsItem, enabled: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: item.icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(enabled ? Color(MuseTheme.blue) : Color(MuseTheme.iconSearch))
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(enabled ? Color(MuseTheme.bluePill) : Color(MuseTheme.grayPill))
                )
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(enabled ? Color(MuseTheme.textPrimary) : Color(MuseTheme.textMuted))
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundColor(Color(MuseTheme.textDim))
                }
            }
            Spacer(minLength: 0)
            if enabled {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Color(MuseTheme.textMuted))
            } else {
                Text("后续")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(MuseTheme.textDim))
            }
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }
}

@MainActor
final class MuseSettingsViewController: UIHostingController<MuseSettingsView> {
    init(onClose: @escaping () -> Void) {
        super.init(rootView: MuseSettingsView(onClose: onClose))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
