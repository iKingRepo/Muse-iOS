import Foundation
import UIKit

struct MuseMigrationSnapshot: Codable {
    var document: MuseBackupDocument
    var currentId: String
    var container: String
    var appVersion: String
    var appBuild: String
    var savedAt: Date
}

@MainActor
final class MuseMigrationStore {
    static let shared = MuseMigrationStore()

    private let defaults: UserDefaults
    private let key = "muse.migration.snapshot.v1"
    private let pendingKey = "muse.migration.pendingRestore"

    private init() {
        defaults = UserDefaults(suiteName: "com.ikingrepo.musefloat") ?? .standard
    }

    var currentContainer: String { NSHomeDirectory() }
    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
    var appBuild: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    var hasPendingRestore: Bool { defaults.bool(forKey: pendingKey) }

    func setPendingRestore(_ pending: Bool) {
        defaults.set(pending, forKey: pendingKey)
        defaults.synchronize()
    }

    func snapshot() -> MuseMigrationSnapshot? {
        guard let data = defaults.data(forKey: key) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(MuseMigrationSnapshot.self, from: data)
    }

    func missingAccountIDs() -> [String] {
        MuseAccountStore.shared.loadIfNeeded()
        guard let saved = snapshot() else { return [] }
        let current = Set(MuseAccountStore.shared.accounts.map(\.id))
        return saved.document.accounts.map(\.account.id).filter { !current.contains($0) }
    }

    func shouldOfferMigration() -> Bool {
        guard let saved = snapshot(), !missingAccountIDs().isEmpty else { return false }
        let containerChanged = saved.container != currentContainer
        let versionChanged = saved.appVersion != appVersion || saved.appBuild != appBuild
        return containerChanged || versionChanged
    }

    /// 保存在全局偏好域，不随 App 数据容器切换丢失。
    /// 当前容器与快照容器不同且仍有缺失账号时，绝不覆盖旧快照。
    func captureIfNeeded(force: Bool = false) {
        MuseAccountStore.shared.loadIfNeeded()
        if !force, hasPendingRestore {
            museLog("migration snapshot kept pending restore")
            return
        }
        if !force, let saved = snapshot(), !missingAccountIDs().isEmpty {
            let containerChanged = saved.container != currentContainer
            let versionChanged = saved.appVersion != appVersion || saved.appBuild != appBuild
            if containerChanged || versionChanged {
                museLog("migration snapshot kept old container=\(saved.container.suffix(12)) current=\(currentContainer.suffix(12))")
                return
            }
        }
        guard let document = MuseBackupManager.shared.makeSnapshotDocument() else { return }
        let saved = MuseMigrationSnapshot(
            document: document,
            currentId: MuseAccountStore.shared.currentId,
            container: currentContainer,
            appVersion: appVersion,
            appBuild: appBuild,
            savedAt: Date()
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(saved) else { return }
        defaults.set(data, forKey: key)
        defaults.synchronize()
        museLog("migration snapshot saved accounts=\(document.accounts.count) bytes=\(data.count) container=\(currentContainer.suffix(12))")
    }
}

enum MusePatchInspector {
    /// 插件只负责检测，不写 app bundle。补丁由 deb postinst 安装。
    static func needsReinstall() -> Bool {
        let framework = Bundle.main.bundlePath + "/Frameworks/GeckoView.framework/Frameworks"
        let jsPath = framework + "/chrome/geckoview/content/geckoview.js"
        let actorsPath = framework + "/actors"
        let fm = FileManager.default
        guard fm.fileExists(atPath: jsPath) else { return false }

        let text = (try? String(contentsOfFile: jsPath, encoding: .utf8)) ?? ""
        let patched = text.contains("const museMatch = /^muse")
        let parent = fm.fileExists(atPath: actorsPath + "/MuseProfileParent.sys.mjs")
        let child = fm.fileExists(atPath: actorsPath + "/MuseProfileChild.sys.mjs")
        let actors = parent && child
        if !patched || !actors {
            museLog("patch missing js=\(patched) actors=\(actors) path=\(Bundle.main.bundlePath)")
            return true
        }
        return false
    }

    static func supportsRuntimeCookies() -> Bool {
        let framework = Bundle.main.bundlePath + "/Frameworks/GeckoView.framework/Frameworks"
        let controller = framework + "/modules/GeckoViewStorageController.sys.mjs"
        let startup = framework + "/moz-src/mobile/shared/components/geckoview/GeckoViewStartup.sys.mjs"
        let fm = FileManager.default
        guard let c = try? String(contentsOfFile: controller, encoding: .utf8),
              let s = try? String(contentsOfFile: startup, encoding: .utf8) else { return false }
        return c.contains("GeckoView:MuseSetCookies") && s.contains("GeckoView:MuseSetCookies")
    }
}

@MainActor
final class MuseMigrationCoordinator {
    static let shared = MuseMigrationCoordinator()

    private var didStart = false
    private var patchWarningShown = false
    private var completion: ((Bool) -> Void)?

    func run(from view: UIView, completion: @escaping (Bool) -> Void) {
        guard !didStart else {
            completion(false)
            return
        }
        didStart = true
        self.completion = completion
        checkPatch(from: view)
    }

    private func finish(_ migrated: Bool) {
        let callback = completion
        completion = nil
        callback?(migrated)
    }

    private func checkPatch(from view: UIView) {
        guard !patchWarningShown, MusePatchInspector.needsReinstall() else {
            checkMigration(from: view)
            return
        }
        patchWarningShown = true
        MuseConfirmViewController.present(
            title: "插件补丁未生效",
            message: "检测到浏览器已更新，Muse 的多账号隔离补丁还没有重新应用。\n请重新安装 MuseFloating，否则账号无法保持登录。",
            confirmTitle: "知道了",
            destructive: false,
            singleButton: true,
            symbol: "exclamationmark.triangle.fill",
            iconTint: MuseTheme.orangeText,
            iconBackground: MuseTheme.orangePill,
            from: view,
            onConfirm: { [weak self] in self?.checkMigration(from: view) },
            onCancel: { [weak self] in self?.checkMigration(from: view) }
        )
    }

    private func checkMigration(from view: UIView) {
        let store = MuseMigrationStore.shared
        guard store.shouldOfferMigration(), let saved = store.snapshot() else {
            finish(false)
            return
        }
        let missing = store.missingAccountIDs()
        guard !missing.isEmpty else {
            finish(false)
            return
        }

        let oldCount = saved.document.accounts.count
        let currentCount = MuseAccountStore.shared.accounts.count
        let message: String
        let confirmTitle: String
        if currentCount <= 1 {
            message = "检测到旧版本中的 \(oldCount) 个账号。\n是否迁移到当前版本？"
            confirmTitle = "迁移 \(missing.count) 个账号"
        } else {
            message = "检测到旧版本中的 \(oldCount) 个账号，当前已有 \(currentCount) 个。\n将补齐缺失的 \(missing.count) 个账号，不覆盖现有账号。"
            confirmTitle = "补齐 \(missing.count) 个账号"
        }

        MuseConfirmViewController.present(
            title: "浏览器已更新",
            message: message,
            confirmTitle: confirmTitle,
            destructive: false,
            symbol: "arrow.triangle.2.circlepath",
            iconTint: MuseTheme.blueText,
            iconBackground: MuseTheme.bluePill,
            cancelTitle: "稍后",
            from: view,
            onConfirm: { [weak self] in
                self?.migrate(saved: saved, ids: missing, from: view)
            },
            onCancel: { [weak self] in
                museLog("migration postponed")
                self?.finish(false)
            }
        )
    }

    private func migrate(saved: MuseMigrationSnapshot, ids: [String], from view: UIView) {
        do {
            let result = try MuseBackupManager.shared.importMigration(
                saved.document,
                accountIDs: Set(ids),
                preferredCurrentId: saved.currentId
            )
            let runtime = MusePatchInspector.supportsRuntimeCookies()
            museLog("migration applied added=\(result.added) skipped=\(result.skipped) cookies=\(result.cookieRows) runtime=\(runtime)")
            finish(runtime)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak view] in
                guard let view else { return }
                MuseConfirmViewController.present(
                    title: "账号已迁移",
                    message: runtime
                        ? "已迁移 \(result.added) 个账号，登录状态已自动刷新。"
                        : "已迁移 \(result.added) 个账号。\n请完全退出 Reynard 后重新打开，登录状态才会生效。",
                    confirmTitle: "知道了",
                    destructive: false,
                    singleButton: true,
                    symbol: "checkmark.circle.fill",
                    iconTint: MuseTheme.greenText,
                    iconBackground: MuseTheme.greenPill,
                    confirmColor: MuseTheme.green,
                    from: view
                )
            }
        } catch {
            museLog("migration failed \(error.localizedDescription)")
            finish(false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak view] in
                guard let view else { return }
                MuseConfirmViewController.present(
                    title: "迁移失败",
                    message: "账号数据没有被修改，可以稍后从备份页重新导入。",
                    confirmTitle: "知道了",
                    destructive: true,
                    singleButton: true,
                    symbol: "exclamationmark.triangle.fill",
                    from: view
                )
            }
        }
    }
}
