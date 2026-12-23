import SwiftUI

let MusePluginVersion = "0.1.13"

struct MuseSettingsItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let subtitle: String?
    let badge: String?
    let action: (() -> Void)?
}

struct MuseSettingsSection: Identifiable {
    let id: String
    let title: String
    let footer: String?
    let items: [MuseSettingsItem]
}

@MainActor
struct MuseSettingsView: View {
    let onClose: () -> Void

    @State private var showBackup = false

    private var sections: [MuseSettingsSection] {
        [
            MuseSettingsSection(
                id: "account",
                title: "账号",
                footer: "P1 近期 / P2 中期 / P3 远期；带标签的行均为路线图占位。",
                items: [
                    MuseSettingsItem(
                        id: "backup",
                        icon: "externaldrive.fill",
                        title: "备份与恢复",
                        subtitle: "导出或导入账号与 Cookie",
                        badge: nil,
                        action: { showBackup = true }
                    ),
                    MuseSettingsItem(
                        id: "auto-load",
                        icon: "bolt.fill",
                        title: "启动时自动加载",
                        subtitle: "打开 App 自动进入上次使用的账号",
                        badge: "P1",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "proxy",
                        icon: "network",
                        title: "每账号代理与测活",
                        subtitle: "HTTP / HTTPS / SOCKS5，出口 IP 检测",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "workgroup",
                        icon: "arrow.triangle.2.circlepath",
                        title: "合并工作组",
                        subtitle: "周额优先，自动无感接力切号",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "task-board",
                        icon: "rectangle.stack.badge.play",
                        title: "主任务面板",
                        subtitle: "跨账号汇总进行中、待审核、已完成",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "avatar",
                        icon: "person.crop.circle",
                        title: "头像与资料",
                        subtitle: "图片头像、昵称、标签与深链",
                        badge: "P2",
                        action: nil
                    )
                ]
            ),
            MuseSettingsSection(
                id: "appearance",
                title: "外观与交互",
                footer: nil,
                items: [
                    MuseSettingsItem(
                        id: "theme",
                        icon: "circle.lefthalf.filled",
                        title: "外观主题",
                        subtitle: "跟随系统、浅色或深色",
                        badge: "P1",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "language",
                        icon: "globe",
                        title: "界面语言",
                        subtitle: "跟随系统、简体中文或 English",
                        badge: "P1",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "keep-awake",
                        icon: "sun.max.fill",
                        title: "保持屏幕常亮",
                        subtitle: "长任务运行时避免自动锁屏",
                        badge: "P1",
                        action: nil
                    )
                ]
            ),
            MuseSettingsSection(
                id: "automation",
                title: "自动化与内容",
                footer: nil,
                items: [
                    MuseSettingsItem(
                        id: "auto-approve",
                        icon: "checkmark.shield.fill",
                        title: "自动审批助手",
                        subtitle: "L0–L3，按等级处理 Muse 权限弹窗",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "shared-space",
                        icon: "square.stack.3d.up.fill",
                        title: "本地共享区",
                        subtitle: "跨账号汇总文件、笔记与下载产物",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "workflow",
                        icon: "point.3.connected.trianglepath.dotted",
                        title: "工作流 (DAG)",
                        subtitle: "确定性任务编排与跨账号投喂",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "plugins",
                        icon: "puzzlepiece.extension.fill",
                        title: "扩展插件",
                        subtitle: "按需下载，零内置资源与后台占用",
                        badge: "P3",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "download",
                        icon: "arrow.down.circle.fill",
                        title: "下载与媒体",
                        subtitle: "自定义目录、相册保存、语音直通",
                        badge: "P2",
                        action: nil
                    )
                ]
            ),
            MuseSettingsSection(
                id: "system",
                title: "数据与系统",
                footer: nil,
                items: [
                    MuseSettingsItem(
                        id: "encrypted",
                        icon: "lock.doc.fill",
                        title: "加密登录态迁移",
                        subtitle: ".musecred，跨端迁移含登录态的账号",
                        badge: "P2",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "integration",
                        icon: "square.grid.2x2.fill",
                        title: "系统集成",
                        subtitle: "快捷指令、桌面小组件与深链",
                        badge: "P3",
                        action: nil
                    ),
                    MuseSettingsItem(
                        id: "update",
                        icon: "arrow.triangle.2.circlepath",
                        title: "应用内检查更新",
                        subtitle: "查看版本并打开更新页",
                        badge: "P1",
                        action: nil
                    )
                ]
            )
        ]
    }

    var body: some View {
        NavigationView {
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.items) { item in
                            settingsRow(item)
                        }
                    } header: {
                        Text(section.title)
                    } footer: {
                        sectionFooter(section.footer)
                    }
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
                } footer: {
                    Text("路线图仅作占位，具体功能与顺序可能调整。")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    MuseCircleIconButton(symbol: "xmark", label: "关闭") {
                        onClose()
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
    private func sectionFooter(_ text: String?) -> some View {
        if let text {
            Text(text)
        }
    }

    @ViewBuilder
    private func settingsRow(_ item: MuseSettingsItem) -> some View {
        if let action = item.action {
            Button {
                MuseHaptics.tap()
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
                Text(item.badge ?? "规划")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(Color(MuseTheme.textDim))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(MuseTheme.grayPill)))
            }
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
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
