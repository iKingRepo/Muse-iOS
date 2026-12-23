import SwiftUI

@MainActor
struct MuseSettingsView: View {
    let onClose: () -> Void

    @State private var showBackup = false

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        showBackup = true
                    } label: {
                        HStack(spacing: 11) {
                            Image(systemName: "externaldrive.fill")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(Color(MuseTheme.blue))
                                .frame(width: 30, height: 30)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(MuseTheme.bluePill)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("备份与恢复")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(Color(MuseTheme.textPrimary))
                                Text("导出或导入账号与 Cookie")
                                    .font(.system(size: 10.5))
                                    .foregroundColor(Color(MuseTheme.textDim))
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(Color(MuseTheme.textMuted))
                        }
                        .padding(.vertical, 3)
                    }
                    .buttonStyle(.plain)
                } header: {
                    Text("账号")
                }

                Section {
                    Text("更多功能会加在这里")
                        .font(.system(size: 11))
                        .foregroundColor(Color(MuseTheme.textDim))
                } header: {
                    Text("更多")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成", action: onClose)
                }
            }
        }
        .navigationViewStyle(.stack)
        .sheet(isPresented: $showBackup) {
            MuseBackupView(onClose: { showBackup = false })
        }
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
