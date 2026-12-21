import UIKit
import GeckoView
import ImageIO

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
        MuseConfig.lastURL = url
    }
}

@MainActor
final class MuseContentDelegate: NSObject, ContentDelegate {
    func onPageBackgroundColorChange(session: GeckoSession, color: UIColor) {
        MuseWeb.shared.pageBackgroundColorChanged(color)
    }

    func onFirstContentfulPaint(session: GeckoSession) {
        MuseWeb.shared.pageLoadingChanged(false)
    }

    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        MuseSaver.shared.handleExternalResponse(session: session, response: response)
    }
}

@MainActor
final class MuseProgressDelegate: NSObject, ProgressDelegate {
    func onPageStart(session: GeckoSession, url: String) {
        MuseWeb.shared.pageLoadingChanged(true)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        MuseWeb.shared.pageLoadingChanged(false)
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
final class MuseWeb {
    static let shared = MuseWeb()
    private var session: GeckoSession?
    private var navDelegate: MuseNavigationDelegate?
    private var permissionDelegateRef: MusePermissionDelegate?
    private var contentDelegateRef: MuseContentDelegate?
    private var progressDelegateRef: MuseProgressDelegate?
    var onBackgroundColorChange: ((UIColor) -> Void)?
    var onLoadingChange: ((Bool) -> Void)?
    weak var pageController: MusePageController?

    var activeSession: GeckoSession? { session }

    func pageBackgroundColorChanged(_ color: UIColor) {
        onBackgroundColorChange?(color)
    }

    func pageLoadingChanged(_ loading: Bool) {
        onLoadingChange?(loading)
    }

    func attach(to geckoView: GeckoView) -> GeckoSession {
        if let existing = session {
            if geckoView.session !== existing { geckoView.session = existing }
            return existing
        }
        let websiteMode = MuseUserAgent.websiteMode()
        let settings = GeckoSessionSettings(
            websiteMode: websiteMode,
            pageZoom: .default,
            language: LanguageSetting(codes: ["zh-CN", "zh", "en"]),
            sessionContextId: "gvctx6d75736531",
            unsafeSessionContextId: "muse1"
        )
        museLog("ua=\(websiteMode.userAgentOverride ?? "default")")
        let newSession = GeckoSession(settings: settings)
        let delegate = MuseNavigationDelegate()
        let permissionDelegate = MusePermissionDelegate()
        let contentDelegate = MuseContentDelegate()
        let progressDelegate = MuseProgressDelegate()
        newSession.navigationDelegate = delegate
        newSession.permissionDelegate = permissionDelegate
        newSession.contentDelegate = contentDelegate
        newSession.progressDelegate = progressDelegate
        newSession.open()
        navDelegate = delegate
        permissionDelegateRef = permissionDelegate
        contentDelegateRef = contentDelegate
        progressDelegateRef = progressDelegate
        session = newSession
        geckoView.session = newSession
        newSession.setActive(true)
        let url = MuseConfig.lastURL ?? "https://muse.ai/"
        newSession.load(url)
        museLog("session open url=\(url)")
        return newSession
    }

    func setActive(_ active: Bool) {
        session?.setActive(active)
    }

    func reload() {
        session?.reload()
    }
}

@MainActor
final class MuseSidebarView: UIView {
    var onClose: (() -> Void)?
    var onReload: (() -> Void)?
    var onHidden: (() -> Void)?

    private let dim = UIControl()
    private let panel = UIView()
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let reloadButton = UIButton(type: .system)
    private let bodyLabel = UILabel()
    private let hintLabel = UILabel()
    private var panelWidth: CGFloat = 300
    private var animationGeneration = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = true
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.addTarget(self, action: #selector(dimTapped), for: .touchUpInside)
        addSubview(dim)
        panel.backgroundColor = .secondarySystemBackground
        panel.layer.cornerRadius = 18
        panel.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        panel.clipsToBounds = true
        addSubview(panel)
        titleLabel.text = "Muse 账号"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        panel.addSubview(titleLabel)
        closeButton.setTitle("关闭", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        panel.addSubview(closeButton)
        reloadButton.setTitle("  刷新页面", for: .normal)
        reloadButton.setImage(UIImage(systemName: "arrow.clockwise"), for: .normal)
        reloadButton.tintColor = .label
        reloadButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        reloadButton.contentHorizontalAlignment = .leading
        reloadButton.backgroundColor = .tertiarySystemFill
        reloadButton.layer.cornerRadius = 12
        reloadButton.addTarget(self, action: #selector(reloadTapped), for: .touchUpInside)
        panel.addSubview(reloadButton)
        bodyLabel.text = "账号侧边栏（骨架）\n\n后续在这里移植 muse-launcher 的多账号列表、切换与新增。"
        bodyLabel.numberOfLines = 0
        bodyLabel.textColor = .secondaryLabel
        bodyLabel.font = .systemFont(ofSize: 15)
        panel.addSubview(bodyLabel)
        hintLabel.text = "长按悬浮球返回浏览器\nMuse 会在后台保持运行"
        hintLabel.numberOfLines = 0
        hintLabel.textColor = .tertiaryLabel
        hintLabel.font = .systemFont(ofSize: 13)
        panel.addSubview(hintLabel)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyBackgroundColor(_ color: UIColor) {
        panel.backgroundColor = color
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        panelWidth = min(320, bounds.width * 0.82)
        panel.frame = CGRect(x: 0, y: 0, width: panelWidth, height: bounds.height)
        let top = max(safeAreaInsets.top, 24) + 16
        titleLabel.frame = CGRect(x: 20, y: top, width: panelWidth - 96, height: 30)
        closeButton.frame = CGRect(x: panelWidth - 76, y: top, width: 60, height: 30)
        reloadButton.frame = CGRect(x: 16, y: top + 48, width: panelWidth - 32, height: 46)
        bodyLabel.frame = CGRect(x: 20, y: top + 112, width: panelWidth - 40, height: 120)
        hintLabel.frame = CGRect(x: 20, y: bounds.height - safeAreaInsets.bottom - 62, width: panelWidth - 40, height: 48)
    }

    @objc private func dimTapped() { onClose?() }
    @objc private func closeTapped() { onClose?() }
    @objc private func reloadTapped() { onReload?() }

    func show(animated: Bool) {
        animationGeneration += 1
        setNeedsLayout()
        layoutIfNeeded()
        panel.layer.removeAllAnimations()
        dim.layer.removeAllAnimations()
        isHidden = false
        dim.alpha = 0
        panel.transform = CGAffineTransform(translationX: -panelWidth, y: 0)
        UIView.animate(
            withDuration: animated ? 0.28 : 0,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.dim.alpha = 1
            self.panel.transform = .identity
        }
    }

    func hide(animated: Bool) {
        if isHidden {
            onHidden?()
            return
        }
        animationGeneration += 1
        let generation = animationGeneration
        panel.layer.removeAllAnimations()
        dim.layer.removeAllAnimations()
        guard animated else {
            isHidden = true
            dim.alpha = 1
            panel.transform = .identity
            onHidden?()
            return
        }
        UIView.animate(
            withDuration: 0.22,
            delay: 0,
            options: [.curveEaseInOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.dim.alpha = 0
            self.panel.transform = CGAffineTransform(translationX: -self.panelWidth, y: 0)
        } completion: { _ in
            guard generation == self.animationGeneration else { return }
            self.isHidden = true
            self.dim.alpha = 1
            self.panel.transform = .identity
            self.onHidden?()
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
final class MusePageController: UIViewController {
    private let geckoView = GeckoView()
    private let webClip = UIView()
    private let loadingOverlay = UIView()
    private let loadingImageView = UIImageView()
    private var didAttach = false
    private(set) var isSidebarVisible = false
    private var focusedInputOffset: CGFloat = 0
    private var keyboardLayoutTask: Task<Void, Never>?
    private var sidebarWindow: UIWindow?
    private var sidebarView: MuseSidebarView?
    private var currentBackgroundColor: UIColor = .systemBackground
    private var isLoading = false

    override func viewDidLoad() {
        super.viewDidLoad()
        MuseWeb.shared.pageController = self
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
        _ = MuseWeb.shared.attach(to: geckoView)
        setLoading(true)
    }

    func applyBackgroundColor(_ color: UIColor) {
        currentBackgroundColor = color
        view.backgroundColor = color
        webClip.backgroundColor = color
        loadingOverlay.backgroundColor = color
        view.window?.backgroundColor = color
        sidebarView?.applyBackgroundColor(color)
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

    private func ensureSidebarWindow() -> MuseSidebarView? {
        if let existing = sidebarView { return existing }
        guard let scene = view.window?.windowScene else { return nil }
        let window = MuseOverlayWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 2)
        window.backgroundColor = .clear
        window.isOpaque = false
        let host = UIViewController()
        host.view.backgroundColor = .clear
        let content = MuseSidebarView(frame: .zero)
        content.translatesAutoresizingMaskIntoConstraints = false
        content.applyBackgroundColor(currentBackgroundColor)
        content.onClose = { [weak self] in self?.closeSidebar(animated: true) }
        content.onReload = { [weak self] in self?.reloadMuse() }
        content.onHidden = { [weak self] in self?.sidebarWindow?.isHidden = true }
        host.view.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: host.view.topAnchor),
            content.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
        ])
        window.rootViewController = host
        window.isHidden = true
        sidebarWindow = window
        sidebarView = content
        return content
    }

    func openSidebar() {
        guard !isSidebarVisible else { return }
        guard let view = ensureSidebarWindow() else { return }
        isSidebarVisible = true
        sidebarWindow?.isHidden = false
        view.show(animated: true)
        museLog("sidebar open")
    }

    func closeSidebar(animated: Bool) {
        guard isSidebarVisible else { return }
        isSidebarVisible = false
        if let view = sidebarView {
            view.hide(animated: animated)
        } else {
            sidebarWindow?.isHidden = true
        }
        museLog("sidebar close")
    }

    private func reloadMuse() {
        MuseHaptic.light()
        setLoading(true)
        MuseWeb.shared.reload()
        closeSidebar(animated: true)
        museLog("reload page")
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
            self.focusedInputOffset = newOffset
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
        let hw = ballSize.width / 2
        let hh = ballSize.height / 2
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
        let y = max(safe.minY + height / 2, min(hiddenY, safe.maxY - height / 2))
        let x = side == 1 ? safe.minX + width / 2 : safe.maxX - width / 2
        return (image, CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height))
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
        }
        let translation = gesture.translation(in: view)
        ballView.center = CGPoint(x: ballView.center.x + translation.x, y: ballView.center.y + translation.y)
        gesture.setTranslation(.zero, in: view)
        clampBall()
        if gesture.state == .ended || gesture.state == .cancelled || gesture.state == .failed {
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
            if side != 0 && gesture.state == .ended {
                dock(side: side, y: center.y, haptic: true)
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
            self.hiddenSide = side
            self.placed = true
            self.ballView.image = targetImage
            self.ballView.isUserInteractionEnabled = false
            self.layoutHotspot()
            self.hotspotView.isHidden = false
            MuseConfig.ballHiddenSide = side
            MuseConfig.ballHiddenY = Double(self.hiddenY)
            museLog("ball perched side=\(side) y=\(Int(self.hiddenY))")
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
