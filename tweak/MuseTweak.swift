import UIKit
import GeckoView
import ImageIO
import UniformTypeIdentifiers
import PhotosUI

private let kLaunchModeHome = 1
private let kLaunchModeLast = 2
private let kLaunchModeMuse = 3
private let kLongPressReturnBrowser = 1
private let kLongPressForceHome = 2

func museLog(_ message: String) {
    let path = NSTemporaryDirectory() + "MuseFloating.log"
    let line = "\(Date()) \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    if let fh = FileHandle(forWritingAtPath: path) {
        fh.seekToEndOfFile()
        fh.write(data)
        fh.closeFile()
    } else {
        FileManager.default.createFile(atPath: path, contents: data, attributes: nil)
    }
}

@MainActor
enum MuseConfig {
    private static let defaults = UserDefaults(suiteName: "com.ikingrepo.musefloat") ?? .standard
    static let pageZoomLevel = 106

    static var sessionLimit: Int {
        get {
            let value = defaults.integer(forKey: "sessionLimit")
            let configured = value > 0 ? value : 6
            return max(configured, MuseAccountStore.shared.accounts.count)
        }
        set { defaults.set(newValue, forKey: "sessionLimit") }
    }

    static var preloadEnabled: Bool {
        get {
            if defaults.object(forKey: "preloadEnabled") == nil { return true }
            return defaults.bool(forKey: "preloadEnabled")
        }
        set { defaults.set(newValue, forKey: "preloadEnabled") }
    }

    static var preloadBatchSize: Int {
        get {
            let value = defaults.integer(forKey: "preloadBatchSize")
            return value > 0 ? value : 3
        }
        set { defaults.set(newValue, forKey: "preloadBatchSize") }
    }

    static var launchMode: Int {
        get { defaults.object(forKey: "launchMode") as? Int ?? kLaunchModeHome }
        set { defaults.set(newValue, forKey: "launchMode") }
    }

    static var longPressMode: Int {
        get { defaults.object(forKey: "longPressMode") as? Int ?? kLongPressReturnBrowser }
        set { defaults.set(newValue, forKey: "longPressMode") }
    }

    static var lastURL: String? {
        get { defaults.string(forKey: "lastMuseURL") }
        set { defaults.set(newValue, forKey: "lastMuseURL") }
    }

    static var wasInMuse: Bool {
        get { defaults.bool(forKey: "wasInMuse") }
        set { defaults.set(newValue, forKey: "wasInMuse") }
    }

    static var ballX: Double? {
        get { defaults.object(forKey: "ballX") as? Double }
        set { defaults.set(newValue, forKey: "ballX") }
    }

    static var ballY: Double? {
        get { defaults.object(forKey: "ballY") as? Double }
        set { defaults.set(newValue, forKey: "ballY") }
    }

    static var ballHiddenSide: Int {
        get { defaults.integer(forKey: "ballHiddenSide") }
        set { defaults.set(newValue, forKey: "ballHiddenSide") }
    }

    static var ballHiddenY: Double? {
        get { defaults.object(forKey: "ballHiddenY") as? Double }
        set { defaults.set(newValue, forKey: "ballHiddenY") }
    }
}

@MainActor
enum MuseHaptic {
    static func light() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    static func medium() {
        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.prepare()
        generator.impactOccurred()
    }
}

@MainActor
final class MuseNavigationDelegate: NSObject, NavigationDelegate {
    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        guard let url, url.hasPrefix("http://") || url.hasPrefix("https://") else { return }
        MuseWeb.shared.locationChanged(session: session, url: url)
    }
}

@MainActor
final class MuseContentDelegate: NSObject, ContentDelegate {
    func onPageBackgroundColorChange(session: GeckoSession, color: UIColor) {
        MuseWeb.shared.pageBackgroundColorChanged(color, session: session)
    }

    func onFirstContentfulPaint(session: GeckoSession) {
        MuseWeb.shared.pageLoadingChanged(false, session: session)
    }

    func onTitleChange(session: GeckoSession, title: String) {
        MuseWeb.shared.handleProfileTitle(session: session, title: title)
    }

    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        MuseSaver.shared.handleExternalResponse(session: session, response: response)
    }
}

@MainActor
final class MuseProgressDelegate: NSObject, ProgressDelegate {
    func onPageStart(session: GeckoSession, url: String) {
        MuseWeb.shared.pageLoadingChanged(true, session: session)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        MuseWeb.shared.pageStopped(session: session, success: success)
    }
}

@MainActor
final class MusePermissionDelegate: NSObject, PermissionEmbedderDelegate {
    func permissionDelegate(decideContentPermission permission: ContentPermission, session: GeckoSession) async -> ContentPermission.Value {
        museLog("permission content \(permission.permission?.rawValue ?? "unknown") uri=\(permission.uri)")
        return .allow
    }

    func permissionDelegate(decideMediaPermission request: MediaPermissionRequest, session: GeckoSession) async -> Bool {
        museLog("permission media audio=\(request.audioRequested) video=\(request.videoRequested) host=\(request.host)")
        return true
    }
}

@MainActor
enum MuseUserAgent {
    static func websiteMode() -> WebsiteModeSetting {
        let defaults = UserDefaults.standard
        let useAndroid = (defaults.object(forKey: "default.CompatibilitySettings.useAndroidUserAgent") as? Bool) ?? true
        guard useAndroid else { return .mobile }
        let geckoMajor = GeckoRuntime.version.split(whereSeparator: { !$0.isNumber }).first.map(String.init) ?? "0"
        let mobileUserAgent = "Mozilla/5.0 (Android 15; Mobile; rv:\(geckoMajor).0) Gecko/\(geckoMajor).0 Firefox/\(geckoMajor).0"
        let mobilePlatform = "Linux armv81"
        let mobileAppVersion = "5.0 (Android 15)"
        let customUserAgent = defaults.string(forKey: "default.CompatibilitySettings.customUserAgent") ?? ""
        let customPlatform = defaults.string(forKey: "default.CompatibilitySettings.customPlatform") ?? ""
        let customAppVersion = defaults.string(forKey: "default.CompatibilitySettings.customAppVersion") ?? ""
        let customOscpu = defaults.string(forKey: "default.CompatibilitySettings.customOscpu") ?? ""
        let customBuildID = defaults.string(forKey: "default.CompatibilitySettings.customBuildID") ?? ""
        return WebsiteModeSetting(
            userAgentOverride: customUserAgent.isEmpty ? mobileUserAgent : customUserAgent,
            platformOverride: customPlatform.isEmpty ? mobilePlatform : customPlatform,
            appVersionOverride: customAppVersion.isEmpty ? mobileAppVersion : customAppVersion,
            oscpuOverride: customOscpu.isEmpty ? mobilePlatform : customOscpu,
            buildIDOverride: customBuildID.isEmpty ? nil : customBuildID,
            userAgentMode: 0,
            viewportMode: 0
        )
    }
}

@MainActor
final class MuseSessionBundle {
    let accountId: String
    let session: GeckoSession
    let navDelegate: MuseNavigationDelegate
    let permissionDelegate: MusePermissionDelegate
    let contentDelegate: MuseContentDelegate
    let progressDelegate: MuseProgressDelegate
    let uploadDelegate: MuseUploadPromptDelegate
    var lastUsed = Date()
    var lastBackgroundColor: UIColor?

    init(
        accountId: String,
        session: GeckoSession,
        navDelegate: MuseNavigationDelegate,
        permissionDelegate: MusePermissionDelegate,
        contentDelegate: MuseContentDelegate,
        progressDelegate: MuseProgressDelegate,
        uploadDelegate: MuseUploadPromptDelegate
    ) {
        self.accountId = accountId
        self.session = session
        self.navDelegate = navDelegate
        self.permissionDelegate = permissionDelegate
        self.contentDelegate = contentDelegate
        self.progressDelegate = progressDelegate
        self.uploadDelegate = uploadDelegate
    }
}

@MainActor
final class MuseProbeBundle {
    let accountId: String
    let session: GeckoSession
    let navDelegate: MuseNavigationDelegate
    let contentDelegate: MuseContentDelegate
    let progressDelegate: MuseProgressDelegate
    let permissionDelegate: MusePermissionDelegate

    init(
        accountId: String,
        session: GeckoSession,
        navDelegate: MuseNavigationDelegate,
        contentDelegate: MuseContentDelegate,
        progressDelegate: MuseProgressDelegate,
        permissionDelegate: MusePermissionDelegate
    ) {
        self.accountId = accountId
        self.session = session
        self.navDelegate = navDelegate
        self.contentDelegate = contentDelegate
        self.progressDelegate = progressDelegate
        self.permissionDelegate = permissionDelegate
    }
}

@MainActor
final class MuseWeb {
    static let shared = MuseWeb()
    private var bundles: [String: MuseSessionBundle] = [:]
    private var probeBundles: [String: MuseProbeBundle] = [:]
    private var probeAccountBySession: [ObjectIdentifier: String] = [:]
    private var probeStage: [String: String] = [:]
    private var probeTimers: [String: DispatchWorkItem] = [:]
    private var probeQueue: [String] = []
    private var probeInFlight: String?
    private var probeLastAttempt: [String: Date] = [:]
    private var quotaFetchInFlight: Set<String> = []
    private var quotaFetchLastAttempt: [String: Date] = [:]
    private var activeAccountIdValue: String?
    private var loadingByAccount: [String: Bool] = [:]
    private var failedByAccount: Set<String> = []
    private var loginStateByAccount: [String: MuseLoginState] = [:]
    private var loginProbeGeneration = 0
    private var protectedAccountIds: Set<String> = []
    var onBackgroundColorChange: ((UIColor) -> Void)?
    var onPageSettled: ((String) -> Void)?
    var onAccountRefreshFinished: ((String) -> Void)?
    var onStatusChanged: (() -> Void)?
    var onLoadingChange: ((Bool) -> Void)?
    var onAccountChanged: (() -> Void)?
    weak var pageController: MusePageController?

    var activeSession: GeckoSession? {
        guard let id = activeAccountIdValue else { return nil }
        return bundles[id]?.session
    }

    var activeAccountId: String? { activeAccountIdValue }

    func hasSession(for accountId: String) -> Bool {
        bundles[accountId] != nil
    }

    func pageBackgroundColorChanged(_ color: UIColor, session: GeckoSession) {
        guard let bundle = bundles.values.first(where: { $0.session === session }) else { return }
        bundle.lastBackgroundColor = color
        guard bundle.accountId == activeAccountIdValue else { return }
        onBackgroundColorChange?(color)
    }

    func pageLoadingChanged(_ loading: Bool, session: GeckoSession) {
        guard let bundle = bundles.values.first(where: { $0.session === session }) else { return }
        loadingByAccount[bundle.accountId] = loading
        if loading {
            failedByAccount.remove(bundle.accountId)
        } else {
            onPageSettled?(bundle.accountId)
        }
        guard bundle.accountId == activeAccountIdValue else { return }
        onLoadingChange?(loading)
    }

    func pageStopped(session: GeckoSession, success: Bool) {
        guard let bundle = bundles.values.first(where: { $0.session === session }) else { return }
        if !success { failedByAccount.insert(bundle.accountId) }
        museLog("page stop account=\(bundle.accountId) success=\(success)")
        pageLoadingChanged(false, session: session)
        refreshLoginStates()
        onAccountRefreshFinished?(bundle.accountId)
    }

    func isLoading(_ accountId: String) -> Bool {
        loadingByAccount[accountId] == true
    }

    func status(for account: MuseAccount) -> MuseAccountStatus {
        if account.hibernated == true { return .hibernated }
        guard bundles[account.id] != nil else {
            return account.lastURL != nil ? .pendingRestore : .notOpened
        }
        if loadingByAccount[account.id] == true { return .loading }
        if failedByAccount.contains(account.id) { return .failed }
        switch loginStateByAccount[account.id] ?? .unknown {
        case .loggedIn: return .loggedIn
        case .expired: return .expired
        case .loggedOut: return .loggedOut
        case .unknown: return account.lastURL != nil ? .loggedOut : .notOpened
        }
    }

    func handleProfileTitle(session: GeckoSession, title: String) {
        let prefix = "MUSESYNC:"
        guard title.hasPrefix(prefix) else { return }
        let encoded = String(title.dropFirst(prefix.count))
        guard let data = Data(base64Encoded: encoded, options: [.ignoreUnknownCharacters]),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return
        }
        let accountId: String
        if let bundle = bundles.values.first(where: { $0.session === session }) {
            accountId = bundle.accountId
        } else if let probeId = probeAccountBySession[ObjectIdentifier(session)] {
            accountId = probeId
        } else {
            return
        }
        let isProbe = probeAccountBySession[ObjectIdentifier(session)] != nil
        let loginState = loginStateByAccount[accountId] ?? .unknown
        guard loginState == .loggedIn else {
            museLog("profile sync ignored id=\(accountId.prefix(8)) state=\(loginState)")
            return
        }
        let store = MuseAccountStore.shared
        guard let account = store.account(id: accountId) else { return }
        defer {
            if isProbe {
                self.probePayloadReceived(accountId: accountId)
            }
        }

        let name = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let avatar = object["avatar"] as? String ?? ""
        let pct = object["pct"] as? Int
        let reset = (object["reset"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let extra = (object["extra"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let extraPct = object["extraPct"] as? Int

        var changed = false
        if !name.isEmpty, account.onlineName != name { changed = true }
        if avatar.hasPrefix("data:image/"), account.avatarDataURL != avatar { changed = true }
        if let pct, account.quotaFreePercent != pct { changed = true }
        if !reset.isEmpty, account.quotaResetText != reset { changed = true }
        if !extra.isEmpty, account.quotaExtraText != extra { changed = true }
        if let extraPct, pct != nil, account.quotaExtraPercent != extraPct { changed = true }
        guard changed else { return }

        store.update(accountId) { target in
            if !name.isEmpty { target.onlineName = name }
            if avatar.hasPrefix("data:image/") { target.avatarDataURL = avatar }
            if let pct { target.quotaFreePercent = pct }
            if !reset.isEmpty { target.quotaResetText = reset }
            if !extra.isEmpty { target.quotaExtraText = extra }
            if let extraPct, pct != nil { target.quotaExtraPercent = extraPct }
        }
        museLog("profile sync id=\(accountId.prefix(8)) name=\(name) pct=\(pct ?? -1) extra=\(extra)")
        onAccountChanged?()
    }

    func refreshLoginStates() {
        let store = MuseAccountStore.shared
        let accounts = store.accounts
        guard !accounts.isEmpty else { return }
        var contexts: [String: String] = [:]
        for account in accounts {
            contexts[account.id] = store.contextIds(for: account).safe
        }
        loginProbeGeneration += 1
        let generation = loginProbeGeneration
        MuseLoginProbe.shared.probe(contexts: contexts) { [weak self] states in
            guard let self, generation == self.loginProbeGeneration else { return }
            self.loginStateByAccount = states
            for (id, state) in states where state != .loggedIn {
                self.finishProbe(accountId: id)
            }
            let summary = states.map { "\($0.key.prefix(8))=\($0.value)" }.sorted().joined(separator: ",")
            museLog("login states \(summary)")
            self.onStatusChanged?()
            self.scheduleProbeIfNeeded()
        }
    }

    private func probeNeeded(_ account: MuseAccount) -> Bool {
        let hasName = !(account.onlineName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasAvatar = account.avatarDataURL?.hasPrefix("data:image/") == true
        return !hasName || !hasAvatar || account.quotaFreePercent == nil
    }

    private func scheduleProbeIfNeeded() {
        let store = MuseAccountStore.shared
        for account in store.accounts {
            guard loginStateByAccount[account.id] == .loggedIn else { continue }
            if account.quotaFreePercent == nil {
                fetchQuotaIfNeeded(account)
            }
            guard probeNeeded(account) else { continue }
            if probeInFlight == account.id || probeBundles[account.id] != nil || probeQueue.contains(account.id) {
                continue
            }
            if let last = probeLastAttempt[account.id], Date().timeIntervalSince(last) < 120 {
                continue
            }
            probeQueue.append(account.id)
        }
        pumpProbeQueue()
    }

    private func fetchQuotaIfNeeded(_ account: MuseAccount) {
        guard account.quotaFreePercent == nil else { return }
        guard !quotaFetchInFlight.contains(account.id) else { return }
        if let last = quotaFetchLastAttempt[account.id], Date().timeIntervalSince(last) < 120 {
            return
        }
        quotaFetchInFlight.insert(account.id)
        quotaFetchLastAttempt[account.id] = Date()
        let context = MuseAccountStore.shared.contextIds(for: account)
        MuseQuotaProbe.shared.fetch(accountId: account.id, safeContext: context.safe) { [weak self] quota in
            guard let self else { return }
            self.quotaFetchInFlight.remove(account.id)
            guard let quota else {
                museLog("quota fetch failed id=\(account.id.prefix(8))")
                self.scheduleProbeIfNeeded()
                return
            }
            let store = MuseAccountStore.shared
            guard let current = store.account(id: account.id) else { return }
            var changed = false
            if quota.pct >= 0, current.quotaFreePercent != quota.pct { changed = true }
            if !quota.reset.isEmpty, current.quotaResetText != quota.reset { changed = true }
            if !quota.extra.isEmpty, current.quotaExtraText != quota.extra { changed = true }
            if quota.pct >= 0, current.quotaExtraPercent != quota.extraPct { changed = true }
            if changed {
                store.update(account.id) { target in
                    if quota.pct >= 0 { target.quotaFreePercent = quota.pct }
                    if !quota.reset.isEmpty { target.quotaResetText = quota.reset }
                    if !quota.extra.isEmpty { target.quotaExtraText = quota.extra }
                    if quota.pct >= 0 { target.quotaExtraPercent = quota.extraPct }
                }
                museLog("quota sync id=\(account.id.prefix(8)) pct=\(quota.pct) extra=\(quota.extra)")
                self.onAccountChanged?()
            }
            self.probePayloadReceived(accountId: account.id)
        }
    }

    private func pumpProbeQueue() {
        guard probeInFlight == nil, !probeQueue.isEmpty else { return }
        let accountId = probeQueue.removeFirst()
        guard let account = MuseAccountStore.shared.account(id: accountId),
              loginStateByAccount[accountId] == .loggedIn else {
            pumpProbeQueue()
            return
        }
        probeInFlight = accountId
        probeLastAttempt[accountId] = Date()
        startProbe(account: account, stage: "usage")
    }

    private func makeProbeBundle(for account: MuseAccount) -> MuseProbeBundle {
        let context = MuseAccountStore.shared.contextIds(for: account)
        let settings = GeckoSessionSettings(
            websiteMode: MuseUserAgent.websiteMode(),
            pageZoom: PageZoomSetting(level: MuseConfig.pageZoomLevel),
            language: LanguageSetting(codes: ["zh-CN", "zh", "en"])
        )
        let session = GeckoSession(settings: settings)
        let navDelegate = MuseNavigationDelegate()
        let contentDelegate = MuseContentDelegate()
        let progressDelegate = MuseProgressDelegate()
        let permissionDelegate = MusePermissionDelegate()
        session.navigationDelegate = navDelegate
        session.contentDelegate = contentDelegate
        session.progressDelegate = progressDelegate
        session.permissionDelegate = permissionDelegate
        let windowId = "muse" + String(context.safe.dropFirst(5)) + "-" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        session.open(windowId: windowId)
        return MuseProbeBundle(
            accountId: account.id,
            session: session,
            navDelegate: navDelegate,
            contentDelegate: contentDelegate,
            progressDelegate: progressDelegate,
            permissionDelegate: permissionDelegate
        )
    }

    private func startProbe(account: MuseAccount, stage: String) {
        let bundle = makeProbeBundle(for: account)
        probeBundles[account.id] = bundle
        probeAccountBySession[ObjectIdentifier(bundle.session)] = account.id
        probeStage[account.id] = stage
        let url = stage == "profile"
            ? "https://muse.ai/?muse_probe=1"
            : "https://muse.ai/settings/usage?muse_probe=1"
        scheduleProbeTimeout(accountId: account.id)
        bundle.session.load(url)
        museLog("probe start id=\(account.id.prefix(8)) stage=\(stage) url=\(url)")
    }

    private func scheduleProbeTimeout(accountId: String, seconds: TimeInterval = 30) {
        probeTimers.removeValue(forKey: accountId)?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.probeBundles[accountId] != nil else { return }
            self.handleProbeTimeout(accountId: accountId)
        }
        probeTimers[accountId] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func handleProbeTimeout(accountId: String) {
        let stage = probeStage[accountId] ?? "usage"
        if stage == "usage", let account = MuseAccountStore.shared.account(id: accountId) {
            let hasName = !(account.onlineName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let hasAvatar = account.avatarDataURL?.hasPrefix("data:image/") == true
            if account.quotaFreePercent != nil && (!hasName || !hasAvatar) {
                switchProbeToProfile(accountId: accountId)
                return
            }
        }
        museLog("probe timeout id=\(accountId.prefix(8)) stage=\(stage)")
        finishProbe(accountId: accountId)
    }

    private func switchProbeToProfile(accountId: String) {
        guard let bundle = probeBundles[accountId] else {
            finishProbe(accountId: accountId)
            return
        }
        probeStage[accountId] = "profile"
        scheduleProbeTimeout(accountId: accountId)
        bundle.session.load("https://muse.ai/?muse_probe=1")
        museLog("probe profile id=\(accountId.prefix(8))")
    }

    private func probePayloadReceived(accountId: String) {
        guard probeBundles[accountId] != nil,
              let account = MuseAccountStore.shared.account(id: accountId) else { return }
        let hasName = !(account.onlineName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasAvatar = account.avatarDataURL?.hasPrefix("data:image/") == true
        let hasQuota = account.quotaFreePercent != nil
        let stage = probeStage[accountId] ?? "usage"
        if stage == "usage" {
            if hasQuota && hasName && hasAvatar {
                finishProbe(accountId: accountId)
            } else if hasQuota && (!hasName || !hasAvatar) {
                switchProbeToProfile(accountId: accountId)
            }
        } else if hasName && hasAvatar {
            finishProbe(accountId: accountId)
        }
    }

    private func finishProbe(accountId: String) {
        probeTimers.removeValue(forKey: accountId)?.cancel()
        if let bundle = probeBundles.removeValue(forKey: accountId) {
            probeAccountBySession.removeValue(forKey: ObjectIdentifier(bundle.session))
            bundle.session.close()
        }
        probeStage.removeValue(forKey: accountId)
        if probeInFlight == accountId {
            probeInFlight = nil
        }
        pumpProbeQueue()
    }

    func locationChanged(session: GeckoSession, url: String) {
        guard let bundle = bundles.values.first(where: { $0.session === session }) else { return }
        let current = MuseAccountStore.shared.account(id: bundle.accountId)?.lastURL
        guard current != url else { return }
        MuseAccountStore.shared.update(bundle.accountId) { account in
            account.lastURL = url
        }
        if bundle.accountId == activeAccountIdValue {
            MuseConfig.lastURL = url
        }
        onAccountChanged?()
    }

    private func makeBundle(for account: MuseAccount) -> MuseSessionBundle {
        // Temporary account-4-only UA A/B test; logged-in accounts keep Android UA.
        let websiteMode: WebsiteModeSetting
        if account.id == "104F9011-A71F-4E90-B03B-04DED6E9FCE2" {
            websiteMode = WebsiteModeSetting(
                userAgentOverride: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                platformOverride: nil,
                appVersionOverride: nil,
                oscpuOverride: nil,
                buildIDOverride: nil,
                userAgentMode: 0,
                viewportMode: 0
            )
        } else {
            websiteMode = MuseUserAgent.websiteMode()
        }
        let context = MuseAccountStore.shared.contextIds(for: account)
        let settings = GeckoSessionSettings(
            websiteMode: websiteMode,
            pageZoom: PageZoomSetting(level: MuseConfig.pageZoomLevel),
            language: LanguageSetting(codes: ["zh-CN", "zh", "en"])
        )
        museLog("ua=\(websiteMode.userAgentOverride ?? "default") account=\(account.id) context=\(context.safe) unsafe=\(context.raw)")
        let newSession = GeckoSession(settings: settings)
        let delegate = MuseNavigationDelegate()
        let permissionDelegate = MusePermissionDelegate()
        let contentDelegate = MuseContentDelegate()
        let progressDelegate = MuseProgressDelegate()
        let uploadDelegate = MuseUploadPromptDelegate()
        newSession.navigationDelegate = delegate
        newSession.permissionDelegate = permissionDelegate
        newSession.contentDelegate = contentDelegate
        newSession.progressDelegate = progressDelegate
        let museSessionId = "muse" + String(context.safe.dropFirst(5)) + "-" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        newSession.open(windowId: museSessionId)
        museLog("session id=\(museSessionId)")
        // Enable GeckoViewPrompter only after the A1-stable open path.
        newSession.promptDelegate = uploadDelegate
        return MuseSessionBundle(
            accountId: account.id,
            session: newSession,
            navDelegate: delegate,
            permissionDelegate: permissionDelegate,
            contentDelegate: contentDelegate,
            progressDelegate: progressDelegate,
            uploadDelegate: uploadDelegate
        )
    }

    func showAccount(_ account: MuseAccount, in geckoView: GeckoView) -> GeckoSession {
        if let existing = bundles[account.id] {
            existing.lastUsed = Date()
            activeAccountIdValue = account.id
            if geckoView.session !== existing.session {
                geckoView.session = existing.session
            }
            existing.session.setActive(true)
            onLoadingChange?(loadingByAccount[account.id] ?? false)
            if let color = existing.lastBackgroundColor {
                onBackgroundColorChange?(color)
            }
            refreshLoginStates()
            return existing.session
        }

        let bundle = makeBundle(for: account)
        bundles[account.id] = bundle
        activeAccountIdValue = account.id
        geckoView.session = bundle.session
        bundle.session.setActive(true)
        evictIfNeeded(keeping: account.id)

        let url = account.lastURL ?? "https://muse.ai/"
        loadingByAccount[account.id] = true
        onLoadingChange?(true)
        bundle.session.load(url)
        museLog("session open account=\(account.id) url=\(url)")
        refreshLoginStates()
        return bundle.session
    }

    @discardableResult
    func preloadAccount(_ account: MuseAccount) -> GeckoSession? {
        if let existing = bundles[account.id] { return existing.session }
        let bundle = makeBundle(for: account)
        bundles[account.id] = bundle
        evictIfNeeded(keeping: activeAccountIdValue ?? account.id)

        let url = account.lastURL ?? "https://muse.ai/"
        loadingByAccount[account.id] = true
        bundle.session.load(url)
        museLog("session preload account=\(account.id) url=\(url)")
        return bundle.session
    }

    private func evictIfNeeded(keeping accountId: String) {
        let limit = MuseConfig.sessionLimit
        while bundles.count > limit {
            let candidates = bundles.values
                .filter { $0.accountId != accountId && !protectedAccountIds.contains($0.accountId) }
                .sorted { $0.lastUsed < $1.lastUsed }
            guard let victim = candidates.first else { break }
            victim.session.close()
            bundles.removeValue(forKey: victim.accountId)
            loadingByAccount.removeValue(forKey: victim.accountId)
            failedByAccount.remove(victim.accountId)
            loginStateByAccount.removeValue(forKey: victim.accountId)
            museLog("session evict account=\(victim.accountId)")
        }
    }

    func destroyAccount(_ account: MuseAccount) {
        if let bundle = bundles.removeValue(forKey: account.id) {
            if activeAccountIdValue == account.id {
                activeAccountIdValue = nil
            }
            bundle.session.close()
            loadingByAccount.removeValue(forKey: account.id)
            failedByAccount.remove(account.id)
            loginStateByAccount.removeValue(forKey: account.id)
        }
        let context = MuseAccountStore.shared.contextIds(for: account)
        let message: [String: Any?] = ["contextId": context.safe]
        GeckoRuntime.dispatchEvent(type: "GeckoView:ClearSessionContextData", message: message)
        museLog("account destroyed id=\(account.id)")
    }

    func setActive(_ active: Bool) {
        activeSession?.setActive(active)
    }

    func reload() {
        activeSession?.reload()
    }

    func reloadAccount(_ accountId: String) {
        guard let bundle = bundles[accountId] else { return }
        bundle.session.reload()
    }

    func setProtectedAccount(_ accountId: String, _ isProtected: Bool) {
        if isProtected {
            protectedAccountIds.insert(accountId)
        } else {
            protectedAccountIds.remove(accountId)
        }
    }
}

func museMakeAnimatedImage(base64: String) -> UIImage? {
    guard let data = Data(base64Encoded: base64),
          let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    var images: [UIImage] = []
    var duration: TimeInterval = 0
    for index in 0..<count {
        guard let cg = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
        images.append(UIImage(cgImage: cg))
        var delay = 0.04
        if let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any],
           let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            if let unclamped = gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
                delay = unclamped
            } else if let clamped = gif[kCGImagePropertyGIFDelayTime] as? Double, clamped > 0 {
                delay = clamped
            }
        }
        duration += delay
    }
    guard !images.isEmpty else { return nil }
    return UIImage.animatedImage(with: images, duration: duration)
}

@MainActor
final class MusePageController: UIViewController, UIGestureRecognizerDelegate {
    private let geckoView = GeckoView()
    private let webClip = UIView()
    private let loadingOverlay = UIView()
    private let loadingImageView = UIImageView()
    private let sidebar = MuseSidebarView()
    private var didAttach = false
    private(set) var isSidebarVisible = false
    private var focusedInputOffset: CGFloat = 0
    private var keyboardLayoutTask: Task<Void, Never>?
    private var currentBackgroundColor: UIColor = .systemBackground
    private var isLoading = false
    private var pinchLogged = false
    private var statusTimer: Timer?
    private var refreshQueue: [String] = []
    private var refreshInFlight: Set<String> = []
    private var refreshTimeouts: [String: DispatchWorkItem] = [:]
    private var refreshCompleted = 0
    private var refreshTotal = 0
    private var refreshCompletion: (() -> Void)?
    private let refreshConcurrency = 3
    private let refreshTimeout: TimeInterval = 12

    override func viewDidLoad() {
        super.viewDidLoad()
        MuseWeb.shared.pageController = self
        MuseAccountStore.shared.loadIfNeeded()
        view.backgroundColor = .systemBackground

        webClip.translatesAutoresizingMaskIntoConstraints = false
        webClip.backgroundColor = .systemBackground
        webClip.clipsToBounds = true
        view.addSubview(webClip)

        geckoView.translatesAutoresizingMaskIntoConstraints = false
        webClip.addSubview(geckoView)
        NSLayoutConstraint.activate([
            webClip.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webClip.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            webClip.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            webClip.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            geckoView.topAnchor.constraint(equalTo: webClip.topAnchor),
            geckoView.bottomAnchor.constraint(equalTo: webClip.bottomAnchor),
            geckoView.leadingAnchor.constraint(equalTo: webClip.leadingAnchor),
            geckoView.trailingAnchor.constraint(equalTo: webClip.trailingAnchor),
        ])

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.cancelsTouchesInView = true
        pinch.delegate = self
        geckoView.addGestureRecognizer(pinch)

        loadingOverlay.translatesAutoresizingMaskIntoConstraints = false
        loadingOverlay.backgroundColor = .systemBackground
        loadingOverlay.isHidden = true
        view.addSubview(loadingOverlay)
        loadingImageView.translatesAutoresizingMaskIntoConstraints = false
        loadingImageView.contentMode = .scaleAspectFit
        loadingImageView.image = museMakeAnimatedImage(base64: museLoadingGifBase64)
        loadingImageView.isUserInteractionEnabled = false
        loadingOverlay.addSubview(loadingImageView)
        NSLayoutConstraint.activate([
            loadingOverlay.topAnchor.constraint(equalTo: webClip.topAnchor),
            loadingOverlay.bottomAnchor.constraint(equalTo: webClip.bottomAnchor),
            loadingOverlay.leadingAnchor.constraint(equalTo: webClip.leadingAnchor),
            loadingOverlay.trailingAnchor.constraint(equalTo: webClip.trailingAnchor),
            loadingImageView.centerXAnchor.constraint(equalTo: loadingOverlay.centerXAnchor),
            loadingImageView.centerYAnchor.constraint(equalTo: loadingOverlay.centerYAnchor),
            loadingImageView.widthAnchor.constraint(equalToConstant: 72),
            loadingImageView.heightAnchor.constraint(equalToConstant: 72),
        ])

        sidebar.frame = view.bounds
        sidebar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        sidebar.isHidden = true
        sidebar.applyBackgroundColor(currentBackgroundColor)
        sidebar.onClose = { [weak self] in self?.closeSidebar(animated: true) }
        sidebar.onReload = { [weak self] in self?.reloadMuse() }
        sidebar.onRefreshAll = { [weak self] completion in
            self?.refreshAllAccounts(completion: completion)
        }
        MuseWeb.shared.onAccountRefreshFinished = { [weak self] accountId in
            self?.refreshAccountFinished(accountId)
        }
        sidebar.onSelectAccount = { [weak self] id in self?.switchToAccount(id) }
        sidebar.onAdd = { [weak self] in self?.addAccount() }
        sidebar.onSettings = { [weak self] in self?.showSettings() }
        sidebar.onEdit = { [weak self] id in self?.editAccount(id) }
        sidebar.onDelete = { [weak self] id in self?.deleteAccount(id) }
        sidebar.onMove = { [weak self] id, direction in self?.moveAccount(id, direction: direction) }
        view.addSubview(sidebar)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        refreshChrome()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sidebar.frame = view.bounds
    }

    func attachIfNeeded() {
        guard !didAttach else { return }
        didAttach = true
        MuseWeb.shared.onBackgroundColorChange = { [weak self] color in
            self?.applyBackgroundColor(color)
        }
        MuseWeb.shared.onLoadingChange = { [weak self] loading in
            self?.setLoading(loading)
        }
        MuseWeb.shared.onAccountChanged = { [weak self] in
            self?.refreshChrome()
        }
        MuseWeb.shared.onStatusChanged = { [weak self] in
            self?.refreshChrome()
        }
        MuseWeb.shared.onPageSettled = { accountId in
            MusePreloader.shared.accountSettled(accountId)
        }
        MuseMigrationCoordinator.shared.run(from: view) { [weak self] migrated in
            self?.attachInitialPage(migrated: migrated)
        }
    }

    private func attachInitialPage(migrated: Bool) {
        let account = MuseAccountStore.shared.current
        if !MuseWeb.shared.hasSession(for: account.id) {
            setLoading(true)
        }
        _ = MuseWeb.shared.showAccount(account, in: geckoView)
        refreshChrome()
        MuseWeb.shared.refreshLoginStates()
        MusePreloader.shared.start(
            accounts: MuseAccountStore.shared.accounts,
            currentId: account.id,
            in: geckoView
        )
        if migrated {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
                guard let self else { return }
                MuseWeb.shared.reload()
                self.refreshChrome()
                museLog("migration auto reload")
            }
        }
    }

    func refreshChrome() {
        let store = MuseAccountStore.shared
        store.loadIfNeeded()
        var statuses: [String: MuseAccountStatus] = [:]
        for account in store.accounts {
            statuses[account.id] = MuseWeb.shared.status(for: account)
        }
        sidebar.configure(accounts: store.accounts, currentId: store.currentId, statuses: statuses)
    }

    private func refreshAllAccounts(completion: @escaping () -> Void) {
        guard refreshInFlight.isEmpty, refreshQueue.isEmpty else {
            completion()
            return
        }
        let accounts = MuseAccountStore.shared.accounts
        guard !accounts.isEmpty else {
            completion()
            return
        }
        refreshQueue = accounts.map(\.id)
        refreshTotal = accounts.count
        refreshCompleted = 0
        refreshCompletion = completion
        sidebar.setRefreshProgress(completed: 0, total: refreshTotal)
        museLog("refresh all start total=\(refreshTotal) concurrent=\(refreshConcurrency)")
        pumpRefreshQueue()
    }

    private func pumpRefreshQueue() {
        while refreshInFlight.count < refreshConcurrency, !refreshQueue.isEmpty {
            let id = refreshQueue.removeFirst()
            guard let account = MuseAccountStore.shared.account(id: id) else { continue }
            refreshInFlight.insert(id)
            MuseWeb.shared.setProtectedAccount(id, true)
            startRefreshAccount(account)
        }
        if refreshInFlight.isEmpty && refreshQueue.isEmpty {
            finishAllRefresh()
        }
    }

    private func startRefreshAccount(_ account: MuseAccount) {
        let id = account.id
        let work = DispatchWorkItem { [weak self] in
            self?.refreshAccountFinished(id, timedOut: true)
        }
        refreshTimeouts[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + refreshTimeout, execute: work)
        if MuseWeb.shared.hasSession(for: id) {
            if !MuseWeb.shared.isLoading(id) {
                MuseWeb.shared.reloadAccount(id)
            }
        } else {
            _ = MuseWeb.shared.preloadAccount(account)
        }
        museLog("refresh start id=\(id.prefix(8)) inflight=\(refreshInFlight.count) queue=\(refreshQueue.count)")
    }

    private func refreshAccountFinished(_ id: String, timedOut: Bool = false) {
        guard refreshInFlight.contains(id) else { return }
        refreshInFlight.remove(id)
        refreshTimeouts.removeValue(forKey: id)?.cancel()
        MuseWeb.shared.setProtectedAccount(id, false)
        refreshCompleted += 1
        sidebar.setRefreshProgress(completed: refreshCompleted, total: refreshTotal)
        museLog("refresh done id=\(id.prefix(8)) \(refreshCompleted)/\(refreshTotal)\(timedOut ? " timeout" : "")")
        pumpRefreshQueue()
    }

    private func finishAllRefresh() {
        refreshTimeouts.values.forEach { $0.cancel() }
        refreshTimeouts.removeAll()
        MuseWeb.shared.refreshLoginStates()
        refreshChrome()
        let completion = refreshCompletion
        refreshCompletion = nil
        refreshTotal = 0
        refreshCompleted = 0
        museLog("refresh all done")
        completion?()
    }

    @objc private func handleMemoryWarning() {
        MusePreloader.shared.cancel()
    }

    @objc private func handleAppBackground() {
        MuseMigrationStore.shared.captureIfNeeded()
        MusePreloader.shared.cancel()
    }

    private func startStatusPolling() {
        statusTimer?.invalidate()
        statusTimer = Timer.scheduledTimer(
            timeInterval: 10,
            target: self,
            selector: #selector(statusTimerFired),
            userInfo: nil,
            repeats: true
        )
    }

    private func stopStatusPolling() {
        statusTimer?.invalidate()
        statusTimer = nil
    }

    @objc private func statusTimerFired() {
        MuseWeb.shared.refreshLoginStates()
    }

    func applyBackgroundColor(_ color: UIColor) {
        currentBackgroundColor = color
        view.backgroundColor = color
        webClip.backgroundColor = color
        loadingOverlay.backgroundColor = color
        view.window?.backgroundColor = color

        var white: CGFloat = 1
        color.getWhite(&white, alpha: nil)
        let style: UIUserInterfaceStyle = white < 0.5 ? .dark : .light
        sidebar.applyBackgroundColor(color)
    }

    private func setLoading(_ loading: Bool) {
        if loading {
            isLoading = true
            loadingOverlay.backgroundColor = currentBackgroundColor
            loadingOverlay.isHidden = false
            loadingOverlay.alpha = 0
            UIView.animate(withDuration: 0.15) {
                self.loadingOverlay.alpha = 1
            }
        } else {
            isLoading = false
            guard !loadingOverlay.isHidden else { return }
            UIView.animate(
                withDuration: 0.22,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState]
            ) {
                self.loadingOverlay.alpha = 0
            } completion: { _ in
                if !self.isLoading {
                    self.loadingOverlay.isHidden = true
                    self.loadingOverlay.alpha = 1
                }
            }
        }
    }

    func setForeground(_ active: Bool) {
        MuseWeb.shared.setActive(active)
        if !active {
            closeSidebar(animated: false)
            MuseWeb.shared.activeSession?.dismissSoftwareKeyboard()
            resetFocusedInputRelocation(duration: 0, options: [])
        }
    }

    func toggleSidebar() {
        if isSidebarVisible { closeSidebar(animated: true) } else { openSidebar() }
    }

    func openSidebar() {
        guard !isSidebarVisible else { return }
        isSidebarVisible = true
        sidebar.frame = view.bounds
        sidebar.show(animated: true)
        MuseWeb.shared.refreshLoginStates()
        startStatusPolling()
        museLog("sidebar open")
    }

    func closeSidebar(animated: Bool) {
        guard isSidebarVisible else { return }
        isSidebarVisible = false
        stopStatusPolling()
        sidebar.hide(animated: animated)
        museLog("sidebar close")
    }

    private func switchToAccount(_ id: String) {
        let store = MuseAccountStore.shared
        guard let account = store.account(id: id) else { return }
        if didAttach, MuseWeb.shared.activeAccountId == id {
            closeSidebar(animated: true)
            return
        }
        let isNewSession = !MuseWeb.shared.hasSession(for: id)
        store.setCurrent(id)
        refreshChrome()
        closeSidebar(animated: true)
        if isNewSession {
            setLoading(true)
        }
        _ = MuseWeb.shared.showAccount(account, in: geckoView)
        museLog("account switch id=\(id) name=\(account.name)")
    }

    private func showSettings() {
        closeSidebar(animated: false)
        let controller = MuseSettingsViewController {
            MuseOverlay.shared.dismiss(animated: true)
        }
        MuseDialog.present(
            controller,
            from: view,
            animated: true,
            transition: .coverVertical
        )
    }

    private func addAccount() {
        let account = MuseAccountStore.shared.addAccount()
        MuseAccountStore.shared.setCurrent(account.id)
        refreshChrome()
        switchToAccount(account.id)
    }

    private func editAccount(_ id: String) {
        guard let account = MuseAccountStore.shared.account(id: id) else { return }
        let fields: [(String, String)] = [
            ("账号名称", account.name),
            ("头像（1-2 字符或 emoji）", account.avatar),
            ("标签（逗号分隔）", account.tags.joined(separator: ", ")),
        ]
        MuseFormViewController.present(title: "账号设置", fields: fields, from: view) { [weak self] values in
            let name = (values.count > 0 ? values[0] : "").trimmingCharacters(in: .whitespacesAndNewlines)
            let avatar = (values.count > 1 ? values[1] : "").trimmingCharacters(in: .whitespacesAndNewlines)
            let tagText = values.count > 2 ? values[2] : ""
            let tags = tagText
                .components(separatedBy: CharacterSet(charactersIn: ",，、"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            MuseAccountStore.shared.update(id) { target in
                if !name.isEmpty { target.name = String(name.prefix(16)) }
                target.avatar = String(avatar.isEmpty ? "m" : avatar.prefix(2))
                target.tags = tags
            }
            self?.refreshChrome()
        }
    }

    private func deleteAccount(_ id: String) {
        let store = MuseAccountStore.shared
        guard store.accounts.count > 1 else {
            showAlert(title: "无法删除", message: "至少保留一个 Muse 账号。")
            return
        }
        guard let account = store.account(id: id) else { return }
        MuseConfirmViewController.present(
            title: "删除账号？",
            message: "将删除“\(account.displayName)”及其全部隔离数据（Cookie、缓存、登录状态）。",
            confirmTitle: "删除",
            destructive: true,
            from: view,
            onConfirm: { [weak self] in
                guard let self else { return }
                let wasCurrent = store.currentId == id
                MuseWeb.shared.destroyAccount(account)
                store.remove(id)
                self.refreshChrome()
                if wasCurrent {
                    let next = store.current
                    self.setLoading(true)
                    _ = MuseWeb.shared.showAccount(next, in: self.geckoView)
                    museLog("account switch after delete id=\(next.id)")
                }
            }
        )
    }

    private func moveAccount(_ id: String, direction: Int) {
        MuseAccountStore.shared.move(id, direction: direction)
        refreshChrome()
    }

    private func showAlert(title: String, message: String) {
        MuseConfirmViewController.present(
            title: title,
            message: message,
            confirmTitle: "好",
            destructive: false,
            singleButton: true,
            from: view
        )
    }

    private func reloadMuse() {
        setLoading(true)
        MuseWeb.shared.reload()
        closeSidebar(animated: true)
        museLog("reload page")
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        gesture.scale = 1
        if gesture.state == .began && !pinchLogged {
            pinchLogged = true
            museLog("pinch zoom blocked")
        }
        if gesture.state == .ended || gesture.state == .cancelled {
            pinchLogged = false
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        return true
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let frameValue = info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let keyboardFrame = view.convert(frameValue.cgRectValue, from: UIScreen.main.coordinateSpace)
        let overlap = max(0, view.bounds.maxY - keyboardFrame.minY)
        let inset = max(0, overlap - view.safeAreaInsets.bottom)
        let animation = keyboardAnimation(from: info)
        if inset <= 0 {
            resetFocusedInputRelocation(duration: animation.duration, options: animation.options)
            return
        }
        relocateFocusedInput(keyboardFrame: keyboardFrame, duration: animation.duration, options: animation.options)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        let animation = keyboardAnimation(from: notification.userInfo)
        resetFocusedInputRelocation(duration: animation.duration, options: animation.options)
    }

    private func keyboardAnimation(from info: [AnyHashable: Any]?) -> (duration: TimeInterval, options: UIView.AnimationOptions) {
        let duration = info?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        let curveRaw = info?[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt ?? 7
        return (duration, UIView.AnimationOptions(rawValue: curveRaw << 16))
    }

    private func relocateFocusedInput(keyboardFrame: CGRect, duration: TimeInterval, options: UIView.AnimationOptions) {
        keyboardLayoutTask?.cancel()
        keyboardLayoutTask = Task { @MainActor [weak self] in
            guard let self, let session = MuseWeb.shared.activeSession else { return }
            guard let metrics = await session.focusedInputMetrics() else {
                self.resetFocusedInputRelocation(duration: duration, options: options)
                return
            }
            if Task.isCancelled { return }
            self.keyboardLayoutTask = nil

            let base = self.view.convert(self.webClip.bounds, from: self.webClip)
            let clearance: CGFloat = 12
            let focusedInputBottom = base.minY + base.height * metrics.bottomRatio
            let keyboardTop = keyboardFrame.minY
            let maximumViewOffset = max(0, base.maxY - keyboardTop)
            let visibleBottom = max(0, keyboardTop - clearance)
            let elementOffset = max(0, focusedInputBottom - visibleBottom)
            let caretLimit = metrics.caretTop.map { max(0, base.minY + $0 - clearance) }
            let newOffset = min(elementOffset, maximumViewOffset, caretLimit ?? maximumViewOffset)
            guard abs(newOffset - self.focusedInputOffset) > 0.5 else { return }
            self.focusedInputOffset = max(0, newOffset)
            self.animateFocusedInput(duration: duration, options: options)
        }
    }

    private func resetFocusedInputRelocation(duration: TimeInterval, options: UIView.AnimationOptions) {
        keyboardLayoutTask?.cancel()
        keyboardLayoutTask = nil
        guard focusedInputOffset != 0 else { return }
        focusedInputOffset = 0
        animateFocusedInput(duration: duration, options: options)
    }

    private func animateFocusedInput(duration: TimeInterval, options: UIView.AnimationOptions) {
        let transform = CGAffineTransform(translationX: 0, y: -focusedInputOffset)
        guard duration > 0 else {
            geckoView.transform = transform
            return
        }
        UIView.animate(
            withDuration: duration,
            delay: 0,
            options: [options, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.geckoView.transform = transform
        }
    }
}


final class MusePageWindow: UIWindow {}

final class MuseOverlayWindow: UIWindow {
    override var canBecomeKey: Bool { false }
}

@MainActor
final class MusePreloader {
    static let shared = MusePreloader()

    private weak var geckoView: GeckoView?
    private var queue: [String] = []
    private var activeBatch: Set<String> = []
    private var running = false
    private var generation = 0
    private var timeoutWork: DispatchWorkItem?

    func start(accounts: [MuseAccount], currentId: String, in geckoView: GeckoView) {
        self.geckoView = geckoView
        guard MuseConfig.preloadEnabled else { return }
        generation += 1
        queue = [currentId] + accounts.map(\.id).filter { $0 != currentId }
        activeBatch.removeAll()
        running = true
        museLog("preload start accounts=\(queue.count) batch=\(MuseConfig.preloadBatchSize)")
        runNextBatch()
    }

    func cancel() {
        guard running || !queue.isEmpty || !activeBatch.isEmpty else { return }
        generation += 1
        timeoutWork?.cancel()
        timeoutWork = nil
        queue.removeAll()
        activeBatch.removeAll()
        running = false
        museLog("preload cancelled")
    }

    func accountSettled(_ accountId: String) {
        guard activeBatch.contains(accountId) else { return }
        museLog("preload settled id=\(accountId.prefix(8))")
        activeBatch.remove(accountId)
        if activeBatch.isEmpty { finishBatch() }
    }

    private func runNextBatch() {
        guard running else { return }
        guard !queue.isEmpty else {
            running = false
            museLog("preload done")
            return
        }
        let size = max(1, MuseConfig.preloadBatchSize)
        let batch = Array(queue.prefix(size))
        queue.removeFirst(batch.count)
        activeBatch = Set(batch)

        for accountId in batch {
            guard let account = MuseAccountStore.shared.account(id: accountId) else {
                activeBatch.remove(accountId)
                continue
            }
            if MuseWeb.shared.hasSession(for: accountId) {
                if !MuseWeb.shared.isLoading(accountId) { activeBatch.remove(accountId) }
            } else {
                MuseWeb.shared.preloadAccount(account)
            }
        }

        if activeBatch.isEmpty {
            runNextBatch()
            return
        }

        let generation = self.generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.running, generation == self.generation else { return }
            museLog("preload timeout remaining=\(self.activeBatch.count)")
            self.activeBatch.removeAll()
            self.finishBatch()
        }
        timeoutWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
        museLog("preload batch ids=\(batch.joined(separator: ","))")
    }

    private func finishBatch() {
        timeoutWork?.cancel()
        timeoutWork = nil
        runNextBatch()
    }
}

final class MuseBallWindow: UIWindow {
    override var canBecomeKey: Bool { false }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let vc = rootViewController as? MuseBallController else { return nil }
        guard vc.acceptsTouch(atWindowPoint: point) else { return nil }
        return super.hitTest(point, with: event)
    }
}

@MainActor
final class MuseBallController: UIViewController {
    var onTapBall: (() -> Void)?
    var onLongPressBall: (() -> Void)?

    private let ballView = UIImageView()
    private let hotspotView = UIView()
    private let ballSize = CGSize(width: 44, height: 52)
    private var normalImage: UIImage?
    private var perchLeftImage: UIImage?
    private var perchRightImage: UIImage?
    private var placed = false
    private var hiddenSide = 0
    private var isDocking = false
    private var hiddenY: CGFloat = 0
    private var idleTimer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        if let data = Data(base64Encoded: museIconBase64) {
            normalImage = UIImage(data: data)
        }
        if let data = Data(base64Encoded: musePerchLeftBase64) {
            perchLeftImage = UIImage(data: data)
        }
        if let data = Data(base64Encoded: musePerchRightBase64) {
            perchRightImage = UIImage(data: data)
        }
        ballView.image = normalImage
        ballView.contentMode = .scaleAspectFit
        ballView.isUserInteractionEnabled = true
        ballView.isAccessibilityElement = true
        ballView.accessibilityLabel = "Muse 悬浮球"
        ballView.layer.shadowColor = UIColor.black.cgColor
        ballView.layer.shadowOpacity = 0.22
        ballView.layer.shadowRadius = 5
        ballView.layer.shadowOffset = CGSize(width: 0, height: 2)
        ballView.isHidden = true
        ballView.frame = CGRect(origin: .zero, size: ballSize)
        view.addSubview(ballView)

        hotspotView.backgroundColor = .clear
        hotspotView.isUserInteractionEnabled = true
        hotspotView.isHidden = true
        let hotTap = UITapGestureRecognizer(target: self, action: #selector(onHotspotTap(_:)))
        hotspotView.addGestureRecognizer(hotTap)
        view.addSubview(hotspotView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap(_:)))
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(onLongPress(_:)))
        longPress.minimumPressDuration = 0.55
        longPress.allowableMovement = 14
        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan(_:)))
        pan.maximumNumberOfTouches = 1
        tap.require(toFail: longPress)
        tap.require(toFail: pan)
        ballView.addGestureRecognizer(tap)
        ballView.addGestureRecognizer(longPress)
        ballView.addGestureRecognizer(pan)

        hiddenSide = MuseConfig.ballHiddenSide
        hiddenY = CGFloat(MuseConfig.ballHiddenY ?? Double(UIScreen.main.bounds.height * 0.45))
        if hiddenSide == 0 {
            scheduleIdleDock()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if isDocking { return }
        if hiddenSide != 0 {
            ballView.isHidden = false
            ballView.alpha = 1
            ballView.transform = .identity
            ballView.isUserInteractionEnabled = false
            placeDockedPet()
            layoutHotspot()
            hotspotView.isHidden = false
            return
        }
        hotspotView.isHidden = true
        ballView.isUserInteractionEnabled = true
        ballView.image = normalImage
        if !placed {
            placed = true
            let safe = safeBounds()
            let x = MuseConfig.ballX.map { CGFloat($0) } ?? (safe.maxX - ballSize.width / 2 - 8)
            let y = MuseConfig.ballY.map { CGFloat($0) } ?? (safe.minY + safe.height * 0.45)
            ballView.frame = CGRect(x: x - ballSize.width / 2, y: y - ballSize.height / 2, width: ballSize.width, height: ballSize.height)
            hiddenY = y
            ballView.isHidden = false
        }
        clampBall()
    }

    private func safeBounds() -> CGRect {
        return view.bounds.inset(by: view.safeAreaInsets)
    }

    private func clampBall() {
        guard ballView.frame.width > 0 else { return }
        let safe = safeBounds()
        let scale = max(1, ballView.transform.a)
        let hw = ballSize.width * scale / 2
        let hh = ballSize.height * scale / 2
        var center = ballView.center
        center.x = max(safe.minX + hw, min(center.x, safe.maxX - hw))
        center.y = max(safe.minY + hh, min(center.y, safe.maxY - hh))
        ballView.center = center
    }

    private func saveBallPosition() {
        guard hiddenSide == 0 else { return }
        MuseConfig.ballX = Double(ballView.center.x)
        MuseConfig.ballY = Double(ballView.center.y)
    }

    func acceptsTouch(atWindowPoint point: CGPoint) -> Bool {
        let p = view.convert(point, from: nil)
        if hiddenSide != 0 {
            return !hotspotView.isHidden && hotspotView.frame.insetBy(dx: -6, dy: -6).contains(p)
        }
        return !ballView.isHidden && ballView.frame.insetBy(dx: -6, dy: -6).contains(p)
    }

    private func perchGeometry(side: Int) -> (image: UIImage?, frame: CGRect) {
        let image = side == 1 ? perchLeftImage : perchRightImage
        let height: CGFloat = ballSize.height
        let aspect = (image?.size.width ?? 598) / max(1, image?.size.height ?? 1321)
        let width = height * aspect
        let safe = safeBounds()
        let fullBounds = view.bounds
        let y = max(safe.minY + height / 2, min(hiddenY, safe.maxY - height / 2))
        let x = side == 1 ? fullBounds.minX : fullBounds.maxX - width
        return (image, CGRect(x: x, y: y - height / 2, width: width, height: height))
    }

    private func placeDockedPet() {
        let geo = perchGeometry(side: hiddenSide)
        hiddenY = geo.frame.midY
        ballView.frame = geo.frame
        ballView.image = geo.image
    }

    private func layoutHotspot() {
        hotspotView.frame = ballView.frame.insetBy(dx: -10, dy: -10)
    }

    private func scheduleIdleDock() {
        idleTimer?.invalidate()
        idleTimer = nil
        guard hiddenSide == 0 else { return }
        idleTimer = Timer.scheduledTimer(
            timeInterval: 6.0,
            target: self,
            selector: #selector(idleTimerFired),
            userInfo: nil,
            repeats: false
        )
    }

    @objc private func idleTimerFired() {
        guard hiddenSide == 0, !ballView.isHidden else { return }
        let safe = safeBounds()
        let side = ballView.center.x < safe.midX ? 1 : 2
        museLog("auto perch side=\(side)")
        dock(side: side, y: ballView.center.y, haptic: false)
    }

    @objc private func onTap(_ gesture: UITapGestureRecognizer) {
        guard hiddenSide == 0 else { return }
        MuseHaptic.light()
        scheduleIdleDock()
        museLog("ball tap")
        onTapBall?()
    }

    @objc private func onLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, hiddenSide == 0 else { return }
        MuseHaptic.medium()
        scheduleIdleDock()
        museLog("ball long press")
        onLongPressBall?()
    }

    @objc private func onPan(_ gesture: UIPanGestureRecognizer) {
        guard hiddenSide == 0 else { return }
        if gesture.state == .began {
            idleTimer?.invalidate()
            idleTimer = nil
            MuseHaptic.light()
            UIView.animate(
                withDuration: 0.15,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.ballView.transform = CGAffineTransform(scaleX: 1.22, y: 1.22)
            }
        }
        let translation = gesture.translation(in: view)
        ballView.center = CGPoint(x: ballView.center.x + translation.x, y: ballView.center.y + translation.y)
        gesture.setTranslation(.zero, in: view)
        clampBall()
        if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
            let dropped = gesture.state == .ended
            if dropped { MuseHaptic.medium() }
            UIView.animate(
                withDuration: 0.18,
                delay: 0,
                usingSpringWithDamping: 0.72,
                initialSpringVelocity: 0.45,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                self.ballView.transform = .identity
            }
            let center = ballView.center
            let safe = safeBounds()
            let vx = gesture.velocity(in: view).x
            let edgeGap: CGFloat = 28
            var side = 0
            if center.x <= safe.minX + ballSize.width / 2 + edgeGap || (vx < -500 && center.x < safe.minX + ballSize.width * 1.6) {
                side = 1
            } else if center.x >= safe.maxX - ballSize.width / 2 - edgeGap || (vx > 500 && center.x > safe.maxX - ballSize.width * 1.6) {
                side = 2
            }
            if side != 0 && dropped {
                dock(side: side, y: center.y, haptic: false)
            } else {
                saveBallPosition()
                scheduleIdleDock()
            }
        }
    }

    private func dock(side: Int, y: CGFloat, haptic: Bool) {
        idleTimer?.invalidate()
        idleTimer = nil
        hiddenY = y
        let geo = perchGeometry(side: side)
        let targetFrame = geo.frame
        let targetImage = geo.image
        hiddenY = targetFrame.midY
        isDocking = true
        hiddenSide = side
        if haptic { MuseHaptic.light() }
        UIView.animate(
            withDuration: 0.26,
            delay: 0,
            usingSpringWithDamping: 0.82,
            initialSpringVelocity: 0.3,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.ballView.image = targetImage
            self.ballView.frame = targetFrame
        } completion: { _ in
            self.ballView.transform = .identity
            self.isDocking = false
            self.hiddenSide = side
            self.placed = true
            self.ballView.image = targetImage
            self.ballView.isUserInteractionEnabled = false
            self.layoutHotspot()
            self.hotspotView.isHidden = false
            MuseConfig.ballHiddenSide = side
            MuseConfig.ballHiddenY = Double(self.hiddenY)
            museLog("ball perched side=\(side) y=\(Int(self.hiddenY)) x=\(Int(self.ballView.frame.minX))..\(Int(self.ballView.frame.maxX)) w=\(Int(self.view.bounds.width)) ballW=\(Int(self.ballView.frame.width))")
        }
    }

    @objc private func onHotspotTap(_ gesture: UITapGestureRecognizer) {
        guard hiddenSide != 0 else { return }
        MuseHaptic.light()
        idleTimer?.invalidate()
        idleTimer = nil
        hotspotView.isHidden = true
        let side = hiddenSide
        let safe = safeBounds()
        let x = side == 1 ? safe.minX + ballSize.width / 2 + 10 : safe.maxX - ballSize.width / 2 - 10
        ballView.isUserInteractionEnabled = true
        ballView.image = normalImage
        ballView.frame = CGRect(x: x - ballSize.width / 2, y: hiddenY - ballSize.height / 2, width: ballSize.width, height: ballSize.height)
        ballView.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
        hiddenSide = 0
        isDocking = false
        placed = true
        MuseConfig.ballHiddenSide = 0
        UIView.animate(
            withDuration: 0.26,
            delay: 0,
            usingSpringWithDamping: 0.78,
            initialSpringVelocity: 0.4,
            options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
            self.ballView.transform = .identity
        } completion: { _ in
            self.saveBallPosition()
        }
        scheduleIdleDock()
        museLog("ball restored from side=\(side)")
    }
}

@MainActor
final class MuseRuntime: NSObject {
    static let shared = MuseRuntime()
    private var started = false
    private var scene: UIWindowScene?
    private var ballWindow: MuseBallWindow?
    private var ballVC: MuseBallController?
    private var museWindow: MusePageWindow?
    private var museVC: MusePageController?
    private var previousKeyWindow: UIWindow?

    func start() {
        MuseBackupManager.shared.applyPendingRestoreIfNeeded()
        MuseMigrationStore.shared.captureIfNeeded()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        perform(#selector(setupIfNeeded), with: nil, afterDelay: 0.6)
        museLog("tweak loaded")
    }

    @objc private func handleDidBecomeActive() {
        setupIfNeeded()
    }

    @objc private func setupIfNeeded() {
        if started { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else {
            perform(#selector(setupIfNeeded), with: nil, afterDelay: 0.5)
            return
        }
        self.scene = scene
        started = true

        let pageWindow = MusePageWindow(windowScene: scene)
        let pageVC = MusePageController()
        pageWindow.rootViewController = pageVC
        pageWindow.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        pageWindow.backgroundColor = .systemBackground
        pageWindow.isHidden = true
        museWindow = pageWindow
        museVC = pageVC

        let floatingWindow = MuseBallWindow(windowScene: scene)
        let floatingVC = MuseBallController()
        floatingVC.onTapBall = { [weak self] in self?.handleBallTap() }
        floatingVC.onLongPressBall = { [weak self] in self?.handleBallLongPress() }
        floatingWindow.rootViewController = floatingVC
        floatingWindow.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue - 1)
        floatingWindow.backgroundColor = .clear
        floatingWindow.isOpaque = false
        floatingWindow.isHidden = false
        ballWindow = floatingWindow
        ballVC = floatingVC

        museLog("tweak started")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            MuseMigrationStore.shared.captureIfNeeded()
        }
        let mode = MuseConfig.launchMode
        if mode == kLaunchModeMuse || (mode == kLaunchModeLast && MuseConfig.wasInMuse) {
            showMuse()
        }
    }

    private func handleBallTap() {
        if let window = museWindow, !window.isHidden {
            museVC?.toggleSidebar()
        } else {
            showMuse()
        }
    }

    private func handleBallLongPress() {
        guard let window = museWindow, !window.isHidden else { return }
        if MuseConfig.longPressMode == kLongPressForceHome {
            goBrowserHome()
        }
        hideMuse()
    }

    private func showMuse() {
        guard let window = museWindow, let vc = museVC else { return }
        if !window.isHidden { return }
        if let scene {
            previousKeyWindow = scene.windows.first(where: { $0.isKeyWindow && $0 !== window && $0 !== ballWindow })
        }
        MuseConfig.wasInMuse = true
        window.isHidden = false
        window.makeKeyAndVisible()
        vc.attachIfNeeded()
        vc.setForeground(true)
        museLog("show muse")
    }

    private func hideMuse() {
        guard let window = museWindow, !window.isHidden else { return }
        MuseConfig.wasInMuse = false
        museVC?.closeSidebar(animated: false)
        museVC?.setForeground(false)
        window.isHidden = true
        if let previous = previousKeyWindow {
            previous.makeKeyAndVisible()
            previousKeyWindow = nil
        } else if let scene {
            scene.windows.first(where: { $0 !== window && $0 !== ballWindow })?.makeKeyAndVisible()
        }
        museLog("hide muse")
    }

    private func goBrowserHome() {
        guard let scene else { return }
        let selector = NSSelectorFromString("newTabKeyCommand:")
        for window in scene.windows where window !== museWindow && window !== ballWindow {
            guard let root = window.rootViewController else { continue }
            if root.responds(to: selector) {
                root.perform(selector, with: nil)
                return
            }
            for child in root.children where child.responds(to: selector) {
                child.perform(selector, with: nil)
                return
            }
        }
    }
}

@objc(MuseTweakEntry)
@MainActor
final class MuseTweakEntry: NSObject {
    @objc static func start() {
        MuseRuntime.shared.start()
    }
}
