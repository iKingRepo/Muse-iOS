import UIKit
import GeckoView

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
final class MuseWeb {
    static let shared = MuseWeb()
    private var session: GeckoSession?
    private var navDelegate: MuseNavigationDelegate?

    func attach(to geckoView: GeckoView) -> GeckoSession {
        if let existing = session {
            if geckoView.session !== existing { geckoView.session = existing }
            return existing
        }
        let settings = GeckoSessionSettings(
            websiteMode: .mobile,
            pageZoom: .default,
            language: LanguageSetting(codes: ["zh-CN", "zh", "en"]),
            sessionContextId: "gvctx6d75736531",
            unsafeSessionContextId: "muse1"
        )
        let newSession = GeckoSession(settings: settings)
        let delegate = MuseNavigationDelegate()
        newSession.navigationDelegate = delegate
        newSession.open()
        navDelegate = delegate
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
}

@MainActor
final class MuseSidebarView: UIView {
    var onClose: (() -> Void)?

    private let dim = UIControl()
    private let panel = UIView()
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let bodyLabel = UILabel()
    private let hintLabel = UILabel()
    private var panelWidth: CGFloat = 300

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.addTarget(self, action: #selector(dimTapped), for: .touchUpInside)
        addSubview(dim)
        panel.backgroundColor = .secondarySystemBackground
        panel.layer.cornerRadius = 18
        panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMinXMaxYCorner]
        panel.clipsToBounds = true
        addSubview(panel)
        titleLabel.text = "Muse 账号"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        panel.addSubview(titleLabel)
        closeButton.setTitle("关闭", for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        panel.addSubview(closeButton)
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

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        panelWidth = min(320, bounds.width * 0.82)
        panel.frame = CGRect(x: bounds.width - panelWidth, y: 0, width: panelWidth, height: bounds.height)
        let top = max(safeAreaInsets.top, 24) + 16
        titleLabel.frame = CGRect(x: 20, y: top, width: panelWidth - 96, height: 30)
        closeButton.frame = CGRect(x: panelWidth - 76, y: top, width: 60, height: 30)
        bodyLabel.frame = CGRect(x: 20, y: top + 54, width: panelWidth - 40, height: 120)
        hintLabel.frame = CGRect(x: 20, y: bounds.height - safeAreaInsets.bottom - 62, width: panelWidth - 40, height: 48)
    }

    @objc private func dimTapped() { onClose?() }
    @objc private func closeTapped() { onClose?() }

    func show(animated: Bool) {
        isHidden = false
        setNeedsLayout()
        layoutIfNeeded()
        dim.alpha = 0
        panel.transform = CGAffineTransform(translationX: panelWidth, y: 0)
        let duration = animated ? 0.25 : 0
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.dim.alpha = 1
            self.panel.transform = .identity
        }
    }

    func hide(animated: Bool) {
        let duration = animated ? 0.2 : 0
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseIn, .beginFromCurrentState]) {
            self.dim.alpha = 0
            self.panel.transform = CGAffineTransform(translationX: self.panelWidth, y: 0)
        } completion: { _ in
            self.isHidden = true
            self.dim.alpha = 1
            self.panel.transform = .identity
        }
    }
}

@MainActor
final class MusePageController: UIViewController {
    private let geckoView = GeckoView()
    private let sidebar = MuseSidebarView()
    private var didAttach = false
    private(set) var isSidebarVisible = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        geckoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(geckoView)
        NSLayoutConstraint.activate([
            geckoView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            geckoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            geckoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            geckoView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
        sidebar.translatesAutoresizingMaskIntoConstraints = false
        sidebar.isHidden = true
        sidebar.onClose = { [weak self] in self?.closeSidebar(animated: true) }
        view.addSubview(sidebar)
        NSLayoutConstraint.activate([
            sidebar.topAnchor.constraint(equalTo: view.topAnchor),
            sidebar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sidebar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sidebar.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    func attachIfNeeded() {
        guard !didAttach else { return }
        didAttach = true
        _ = MuseWeb.shared.attach(to: geckoView)
    }

    func setForeground(_ active: Bool) {
        MuseWeb.shared.setActive(active)
    }

    func toggleSidebar() {
        if isSidebarVisible { closeSidebar(animated: true) } else { openSidebar() }
    }

    func openSidebar() {
        guard !isSidebarVisible else { return }
        isSidebarVisible = true
        sidebar.show(animated: true)
    }

    func closeSidebar(animated: Bool) {
        guard isSidebarVisible else { return }
        isSidebarVisible = false
        sidebar.hide(animated: animated)
    }
}

final class MusePageWindow: UIWindow {}

final class MuseBallWindow: UIWindow {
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
    private let ballSize = CGSize(width: 72, height: 86)
    private var placed = false
    private var hiddenSide = 0
    private var hiddenY: CGFloat = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        if let data = Data(base64Encoded: museIconBase64) {
            ballView.image = UIImage(data: data)
        }
        ballView.contentMode = .scaleAspectFit
        ballView.isUserInteractionEnabled = true
        ballView.isAccessibilityElement = true
        ballView.accessibilityLabel = "Muse 悬浮球"
        ballView.layer.shadowColor = UIColor.black.cgColor
        ballView.layer.shadowOpacity = 0.25
        ballView.layer.shadowRadius = 8
        ballView.layer.shadowOffset = CGSize(width: 0, height: 3)
        ballView.isHidden = true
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
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if hiddenSide != 0 {
            ballView.isHidden = true
            layoutHotspot()
            hotspotView.isHidden = false
            return
        }
        if !placed {
            placed = true
            let safe = safeBounds()
            let x = MuseConfig.ballX.map { CGFloat($0) } ?? (safe.maxX - ballSize.width / 2 - 8)
            let y = MuseConfig.ballY.map { CGFloat($0) } ?? (safe.minY + safe.height * 0.45)
            ballView.frame = CGRect(x: x - ballSize.width / 2, y: y - ballSize.height / 2, width: ballSize.width, height: ballSize.height)
            hiddenY = y
            clampBall()
            ballView.isHidden = false
        } else {
            clampBall()
        }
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
            return !hotspotView.isHidden && hotspotView.frame.insetBy(dx: -8, dy: -8).contains(p)
        }
        return !ballView.isHidden && ballView.frame.insetBy(dx: -4, dy: -4).contains(p)
    }

    private func layoutHotspot() {
        let safe = safeBounds()
        let width: CGFloat = 34
        let height: CGFloat = 96
        let y = max(safe.minY, min(hiddenY - height / 2, safe.maxY - height))
        let x = hiddenSide == 1 ? safe.minX : safe.maxX - width
        hotspotView.frame = CGRect(x: x, y: y, width: width, height: height)
    }

    @objc private func onTap(_ gesture: UITapGestureRecognizer) {
        guard hiddenSide == 0 else { return }
        MuseHaptic.light()
        museLog("ball tap")
        onTapBall?()
    }

    @objc private func onLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, hiddenSide == 0 else { return }
        MuseHaptic.medium()
        museLog("ball long press")
        onLongPressBall?()
    }

    @objc private func onPan(_ gesture: UIPanGestureRecognizer) {
        guard hiddenSide == 0 else { return }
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
                dock(side: side, y: center.y)
            } else {
                saveBallPosition()
            }
        }
    }

    private func dock(side: Int, y: CGFloat) {
        let safe = safeBounds()
        let clampedY = max(safe.minY + ballSize.height / 2, min(y, safe.maxY - ballSize.height / 2))
        hiddenY = clampedY
        let targetX = side == 1 ? safe.minX + ballSize.width / 2 - 6 : safe.maxX - ballSize.width / 2 + 6
        MuseHaptic.light()
        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.ballView.center = CGPoint(x: targetX, y: clampedY)
            self.ballView.alpha = 0
            self.ballView.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
        } completion: { _ in
            self.ballView.isHidden = true
            self.ballView.alpha = 1
            self.ballView.transform = .identity
            self.hiddenSide = side
            self.layoutHotspot()
            self.hotspotView.isHidden = false
            MuseConfig.ballHiddenSide = side
            MuseConfig.ballHiddenY = Double(clampedY)
            museLog("ball docked side=\(side) y=\(Int(clampedY))")
        }
    }

    @objc private func onHotspotTap(_ gesture: UITapGestureRecognizer) {
        guard hiddenSide != 0 else { return }
        MuseHaptic.light()
        hotspotView.isHidden = true
        let side = hiddenSide
        let safe = safeBounds()
        let x = side == 1 ? safe.minX + ballSize.width / 2 + 8 : safe.maxX - ballSize.width / 2 - 8
        ballView.center = CGPoint(x: x, y: hiddenY)
        ballView.transform = CGAffineTransform(scaleX: 0.6, y: 0.6)
        ballView.alpha = 0
        ballView.isHidden = false
        hiddenSide = 0
        MuseConfig.ballHiddenSide = 0
        UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.ballView.alpha = 1
            self.ballView.transform = .identity
        } completion: { _ in
            self.saveBallPosition()
        }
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
