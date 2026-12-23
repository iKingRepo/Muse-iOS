import UIKit

final class MuseAccountCard: UIView, UIGestureRecognizerDelegate {
    var onSelect: (() -> Void)?
    var onMore: (() -> Void)?
    var onLongPress: (() -> Void)?

    private let avatarImage = UIImageView()
    private let avatarFallback = UIView()
    private let avatarLabel = UILabel()
    private let avatarRing = UIView()
    private let nameLabel = UILabel()
    private let pill = UIView()
    private let pillDot = UIView()
    private let pillSpinner = UIActivityIndicatorView(style: .medium)
    private let pillLabel = UILabel()
    private let moreButton = UIButton(type: .system)
    private let divider = UIView()
    private let freeTitle = UILabel()
    private let freeValue = UILabel()
    private let freeSub = UILabel()
    private let freeTrack = UIView()
    private let freeFill = UIView()
    private let extraTitle = UILabel()
    private let extraValue = UILabel()
    private let extraSub = UILabel()
    private let extraTrack = UIView()
    private let extraFill = UIView()

    private var freePercent = 0
    private var extraPercent = 0
    private var isActiveCard = false

    private static let palette: [UIColor] = [
        UIColor(red: 0.25, green: 0.55, blue: 1.00, alpha: 1),
        UIColor(red: 0.91, green: 0.54, blue: 0.10, alpha: 1),
        UIColor(red: 0.16, green: 0.71, blue: 0.30, alpha: 1),
        UIColor(red: 0.54, green: 0.36, blue: 0.84, alpha: 1),
        UIColor(red: 0.91, green: 0.29, blue: 0.44, alpha: 1),
        UIColor(red: 0.09, green: 0.72, blue: 0.72, alpha: 1),
        UIColor(red: 0.43, green: 0.48, blue: 0.55, alpha: 1),
        UIColor(red: 0.60, green: 0.65, blue: 0.71, alpha: 1),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 22
        layer.borderWidth = 1
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 7
        layer.shadowOffset = CGSize(width: 0, height: 3)

        avatarRing.layer.cornerRadius = 23
        avatarRing.layer.borderWidth = 2
        avatarRing.isHidden = true
        avatarFallback.clipsToBounds = true
        avatarFallback.layer.cornerRadius = 20
        avatarLabel.textAlignment = .center
        avatarLabel.textColor = .white
        avatarLabel.font = .systemFont(ofSize: 15, weight: .bold)
        avatarFallback.addSubview(avatarLabel)
        avatarImage.clipsToBounds = true
        avatarImage.layer.cornerRadius = 20
        avatarImage.contentMode = .scaleAspectFill
        avatarImage.isHidden = true

        nameLabel.textColor = MuseTheme.textPrimary
        nameLabel.font = .systemFont(ofSize: 16.5, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingTail

        pill.clipsToBounds = true
        pill.layer.cornerCurve = .continuous
        pillDot.layer.cornerRadius = 3
        pillSpinner.hidesWhenStopped = true
        pillSpinner.transform = CGAffineTransform(scaleX: 0.45, y: 0.45)
        pillLabel.font = .systemFont(ofSize: 10.5, weight: .semibold)
        pillLabel.lineBreakMode = .byTruncatingTail
        pill.addSubview(pillDot)
        pill.addSubview(pillSpinner)
        pill.addSubview(pillLabel)

        moreButton.setImage(
            UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold)),
            for: .normal
        )
        moreButton.tintColor = MuseTheme.iconPrimary
        moreButton.addTarget(self, action: #selector(moreTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: moreButton, scale: 0.94)

        for label in [freeTitle, freeSub, extraTitle, extraSub] {
            label.font = .systemFont(ofSize: 10.5, weight: .regular)
            label.textColor = MuseTheme.textMuted
            label.lineBreakMode = .byTruncatingTail
        }
        for label in [freeValue, extraValue] {
            label.font = .monospacedDigitSystemFont(ofSize: 14, weight: .bold)
            label.lineBreakMode = .byTruncatingTail
        }
        for bar in [freeTrack, freeFill, extraTrack, extraFill] {
            bar.layer.cornerRadius = 3
        }
        freeTrack.backgroundColor = MuseTheme.barTrack
        extraTrack.backgroundColor = MuseTheme.barTrack
        freeFill.layer.cornerRadius = 3
        extraFill.layer.cornerRadius = 3
        divider.backgroundColor = MuseTheme.line

        for view in [avatarRing, avatarFallback, avatarImage, nameLabel, pill, moreButton,
                     divider, freeTitle, freeValue, freeSub, freeTrack, freeFill,
                     extraTitle, extraValue, extraSub, extraTrack, extraFill] {
            addSubview(view)
        }

        let tap = UITapGestureRecognizer(target: self, action: #selector(selectTapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        long.minimumPressDuration = 0.45
        long.delegate = self
        addGestureRecognizer(long)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshBorder()
    }

    private func refreshBorder() {
        layer.borderColor = (isActiveCard ? MuseTheme.cardActiveBorder : MuseTheme.cardBorder)
            .resolvedColor(with: traitCollection).cgColor
        layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.0 : 0.10
    }

    func configure(account: MuseAccount, active: Bool, status: MuseAccountStatus) {
        isActiveCard = active
        backgroundColor = active ? MuseTheme.cardActive : MuseTheme.cardBackground
        refreshBorder()
        avatarRing.isHidden = !active
        avatarRing.layer.borderColor = MuseTheme.cardActiveBorder.resolvedColor(with: traitCollection).cgColor

        if let image = MuseAvatarCache.image(for: account) {
            avatarImage.image = image
            avatarImage.isHidden = false
            avatarFallback.isHidden = true
        } else {
            avatarImage.isHidden = true
            avatarFallback.isHidden = false
            let name = account.displayName
            avatarLabel.text = String(name.prefix(1)).uppercased()
            let sum = name.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 997 }
            avatarFallback.backgroundColor = Self.palette[sum % Self.palette.count]
        }

        nameLabel.text = account.displayName
        moreButton.tintColor = active ? MuseTheme.blueText : MuseTheme.iconPrimary

        applyPill(status)
        freeTitle.text = "免费版"
        extraTitle.text = "额外额度"

        if let pct = account.quotaFreePercent {
            let color = quotaColor(pct)
            freeValue.text = "已使用 \(pct)%"
            freeValue.textColor = color
            freeFill.backgroundColor = color
            freeSub.text = account.quotaResetText ?? "—"
            freeSub.textColor = MuseTheme.textDim
            freePercent = max(0, min(100, pct))
        } else {
            freeValue.text = "—"
            freeValue.textColor = MuseTheme.textDim
            freeFill.backgroundColor = MuseTheme.textDim
            freeSub.text = "未同步"
            freeSub.textColor = MuseTheme.textDim
            freePercent = 0
        }

        if let extra = account.quotaExtraText, !extra.isEmpty {
            extraValue.text = "剩余 \(extra)"
            extraValue.textColor = MuseTheme.textPrimary
            extraSub.text = "从不过期"
            extraSub.textColor = MuseTheme.textDim
        } else {
            extraValue.text = "—"
            extraValue.textColor = MuseTheme.textDim
            extraSub.text = "未同步"
            extraSub.textColor = MuseTheme.textDim
        }
        extraPercent = max(0, min(100, account.quotaExtraPercent ?? 0))
        extraFill.backgroundColor = quotaColor(extraPercent)

        setNeedsLayout()
    }

    private func applyPill(_ status: MuseAccountStatus) {
        let style = MuseAccountStatus.pillStyle(for: status)
        pill.backgroundColor = style.bg
        pill.layer.borderWidth = style.outline ? 1 : 0
        pill.layer.borderColor = style.fg.withAlphaComponent(0.55).resolvedColor(with: traitCollection).cgColor
        pillLabel.text = status.museText
        pillLabel.textColor = style.fg
        pillDot.backgroundColor = style.fg
        pillDot.isHidden = style.spinner
        if style.spinner {
            pillSpinner.color = style.fg
            pillSpinner.startAnimating()
        } else {
            pillSpinner.stopAnimating()
        }
    }

    private func quotaColor(_ value: Int) -> UIColor {
        if value <= 50 { return MuseTheme.greenText }
        if value <= 75 { return MuseTheme.blueText }
        if value <= 90 { return MuseTheme.orangeText }
        return MuseTheme.redText
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        let path = UIBezierPath(roundedRect: bounds, cornerRadius: 22)
        layer.shadowPath = path.cgPath

        avatarFallback.frame = CGRect(x: 12, y: 9, width: 40, height: 40)
        avatarImage.frame = avatarFallback.frame
        avatarLabel.frame = avatarFallback.bounds
        avatarRing.frame = CGRect(x: 9.5, y: 6.5, width: 45, height: 45)

        moreButton.frame = CGRect(x: w - 44, y: 14, width: 34, height: 30)

        let nameX: CGFloat = 66
        let maxNameWidth = max(40, moreButton.frame.minX - nameX - 8)
        let nameWidth = min(maxNameWidth, ceil(nameLabel.intrinsicContentSize.width))
        nameLabel.frame = CGRect(x: nameX, y: 16, width: nameWidth, height: 22)

        let pillTextWidth = ceil(pillLabel.intrinsicContentSize.width)
        let pillWidth = min(128, max(52, pillTextWidth + 24))
        let pillX = min(moreButton.frame.minX - 6 - pillWidth, nameX + nameWidth + 8)
        pill.frame = CGRect(x: pillX, y: 17, width: pillWidth, height: 20)
        pill.layer.cornerRadius = pill.bounds.height / 2
        pillDot.frame = CGRect(x: 6, y: 7, width: 6, height: 6)
        pillSpinner.center = CGPoint(x: 9, y: 10)
        pillLabel.frame = CGRect(x: 15, y: 2, width: max(0, pillWidth - 19), height: 16)

        let top: CGFloat = 56
        let dividerX = w * 0.48
        let leftX: CGFloat = 12
        let leftW = max(60, dividerX - leftX - 10)
        let rightX = dividerX + 12
        let rightW = max(60, w - 12 - rightX)
        let barY = h - 14
        let barH: CGFloat = 6

        freeTitle.frame = CGRect(x: leftX, y: top, width: leftW, height: 14)
        freeValue.frame = CGRect(x: leftX, y: top + 16, width: leftW, height: 20)
        freeSub.frame = CGRect(x: leftX, y: top + 38, width: leftW, height: 14)
        freeTrack.frame = CGRect(x: leftX, y: barY, width: leftW, height: barH)
        let freeWidth = freePercent > 0 ? max(6, leftW * CGFloat(freePercent) / 100.0) : 0
        freeFill.frame = CGRect(x: leftX, y: barY, width: freeWidth, height: barH)

        divider.frame = CGRect(x: dividerX, y: top, width: 1, height: max(0, barY - top - 3))

        extraTitle.frame = CGRect(x: rightX, y: top, width: rightW, height: 14)
        extraValue.frame = CGRect(x: rightX, y: top + 16, width: rightW, height: 20)
        extraSub.frame = CGRect(x: rightX, y: top + 38, width: rightW, height: 14)
        extraTrack.frame = CGRect(x: rightX, y: barY, width: rightW, height: barH)
        let extraWidth = extraPercent > 0 ? max(6, rightW * CGFloat(extraPercent) / 100.0) : 0
        extraFill.frame = CGRect(x: rightX, y: barY, width: extraWidth, height: barH)
    }

    @objc private func selectTapped() {
        MuseHaptic.light()
        onSelect?()
    }
    @objc private func moreTapped() { onMore?() }
    @objc private func longPressed(_ gesture: UILongPressGestureRecognizer) {
        if gesture.state == .began { onLongPress?() }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view: UIView? = touch.view
        while let current = view {
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }
}

enum MuseAvatarCache {
    private static var cache: [String: UIImage] = [:]

    static func image(for account: MuseAccount) -> UIImage? {
        guard let raw = account.avatarDataURL, raw.hasPrefix("data:image/") else { return nil }
        let key = account.id + "|" + String(raw.hashValue)
        if let cached = cache[key] { return cached }
        guard let comma = raw.firstIndex(of: ",") else { return nil }
        let payload = String(raw[raw.index(after: comma)...])
        guard let data = Data(base64Encoded: payload, options: [.ignoreUnknownCharacters]),
              let image = UIImage(data: data) else { return nil }
        cache[key] = image
        return image
    }
}

final class MuseSidebarView: UIView, UITextFieldDelegate, UIScrollViewDelegate {
    var onClose: (() -> Void)?
    var onReload: (() -> Void)?
    var onRefreshAll: ((@escaping () -> Void) -> Void)?
    var onSelectAccount: ((String) -> Void)?
    var onAdd: (() -> Void)?
    var onSettings: (() -> Void)?
    var onEdit: ((String) -> Void)?
    var onDelete: ((String) -> Void)?
    var onMove: ((String, Int) -> Void)?

    private let dim = UIControl()
    private let panel = UIView()
    private let titleLabel = UILabel()
    private let reloadButton = UIButton(type: .system)
    private let settingsButton = UIButton(type: .system)
    private let searchBox = UIView()
    private let refreshHeader = UIView()
    private let refreshSpinner = UIActivityIndicatorView(style: .medium)
    private let refreshLabel = UILabel()
    private let refreshThreshold: CGFloat = 64
    private var refreshArmed = false
    private var isRefreshingList = false
    private var listRefreshGeneration = 0
    private let searchIcon = UIImageView()
    private let searchField = UITextField()
    private let scrollView = UIScrollView()
    private let fadeContainer = UIView()
    private let topFade = CAGradientLayer()
    private let bottomFade = CAGradientLayer()
    private let emptyLabel = UILabel()
    private let addCard = UIControl()
    private var addCardNaturalY: CGFloat = 0
    private var addCardPinnedY: CGFloat = 0
    private var addCardOverflows = false
    private let addCircle = UIView()
    private let addPlus = UIImageView()
    private let addTitle = UILabel()
    private let addSub = UILabel()

    private let cardHeight: CGFloat = 124
    private let cardGap: CGFloat = 8
    private var panelWidth: CGFloat = 330
    private var animationGeneration = 0
    private var accounts: [MuseAccount] = []
    private var currentId = ""
    private var statuses: [String: MuseAccountStatus] = [:]
    private var cards: [MuseAccountCard] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false

        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.addTarget(self, action: #selector(dimTapped), for: .touchUpInside)
        addSubview(dim)

        panel.backgroundColor = MuseTheme.sidebarBackground
        panel.clipsToBounds = true
        panel.layer.cornerRadius = 26
        panel.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        addSubview(panel)

        titleLabel.text = "Muse 账号"
        titleLabel.textColor = MuseTheme.textPrimary
        titleLabel.font = .systemFont(ofSize: 25, weight: .bold)
        panel.addSubview(titleLabel)

        configureHeaderButton(reloadButton, symbol: "arrow.clockwise", pointSize: 14, action: #selector(reloadTapped))
        panel.addSubview(reloadButton)
        configureHeaderButton(settingsButton, symbol: "gearshape", pointSize: 14, action: #selector(settingsTapped))
        panel.addSubview(settingsButton)

        searchBox.backgroundColor = MuseTheme.sidebarFill
        searchBox.layer.cornerRadius = 19
        panel.addSubview(searchBox)

        searchIcon.image = UIImage(
            systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        )
        searchIcon.tintColor = MuseTheme.iconSearch
        searchBox.addSubview(searchIcon)

        searchField.textColor = MuseTheme.textPrimary
        searchField.font = .systemFont(ofSize: 14.5)
        searchField.attributedPlaceholder = NSAttributedString(
            string: "搜索账号或标签",
            attributes: [.foregroundColor: MuseTheme.textDim]
        )
        searchField.returnKeyType = .search
        searchField.clearButtonMode = .whileEditing
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(searchChanged), for: .editingChanged)
        searchBox.addSubview(searchField)

        scrollView.delegate = self
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.clipsToBounds = true
        panel.addSubview(scrollView)

        refreshHeader.isUserInteractionEnabled = false
        refreshHeader.alpha = 0
        panel.addSubview(refreshHeader)
        refreshSpinner.color = MuseTheme.iconPrimary
        refreshSpinner.hidesWhenStopped = true
        refreshHeader.addSubview(refreshSpinner)
        refreshLabel.text = "下拉刷新"
        refreshLabel.textColor = MuseTheme.textMuted
        refreshLabel.font = .systemFont(ofSize: 12, weight: .medium)
        refreshLabel.textAlignment = .center
        refreshHeader.addSubview(refreshLabel)

        fadeContainer.backgroundColor = .clear
        fadeContainer.isUserInteractionEnabled = false
        panel.addSubview(fadeContainer)
        for fade in [topFade, bottomFade] {
            fade.startPoint = CGPoint(x: 0.5, y: 0)
            fade.endPoint = CGPoint(x: 0.5, y: 1)
            fade.isHidden = true
            fadeContainer.layer.addSublayer(fade)
        }
        panel.bringSubviewToFront(refreshHeader)

        emptyLabel.text = "没有匹配的账号"
        emptyLabel.textColor = MuseTheme.textDim
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textAlignment = .center
        scrollView.addSubview(emptyLabel)

        addCard.backgroundColor = MuseTheme.cardBackground
        addCard.layer.cornerRadius = 22
        addCard.layer.borderWidth = 1
        addCard.layer.borderColor = MuseTheme.cardBorder.resolvedColor(with: traitCollection).cgColor
        addCard.layer.shadowColor = UIColor.black.cgColor
        addCard.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.0 : 0.10
        addCard.layer.shadowRadius = 7
        addCard.layer.shadowOffset = CGSize(width: 0, height: 3)
        addCard.clipsToBounds = false
        addCard.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: addCard, scale: 0.985)
        panel.addSubview(addCard)

        addCircle.backgroundColor = MuseTheme.blue.withAlphaComponent(0.14)
        addCircle.layer.cornerRadius = 20
        addCircle.isUserInteractionEnabled = false
        addCard.addSubview(addCircle)

        addPlus.image = UIImage(
            systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
        )
        addPlus.tintColor = MuseTheme.blue
        addPlus.isUserInteractionEnabled = false
        addCard.addSubview(addPlus)

        addTitle.text = "添加 Muse 账号"
        addTitle.textColor = MuseTheme.textPrimary
        addTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        addCard.addSubview(addTitle)

        addSub.text = "已登录 0 个 · 未登录 0 个"
        addSub.textColor = MuseTheme.textMuted
        addSub.font = .systemFont(ofSize: 11)
        addCard.addSubview(addSub)

        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configureHeaderButton(_ button: UIButton, symbol: String, pointSize: CGFloat, action: Selector) {
        button.setImage(
            UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)),
            for: .normal
        )
        button.tintColor = MuseTheme.iconPrimary
        button.backgroundColor = MuseTheme.sidebarFill
        button.layer.cornerRadius = 17
        button.addTarget(self, action: action, for: .touchUpInside)
        MusePressFeedback.attach(to: button, scale: 0.94)
    }

    func applyBackgroundColor(_ color: UIColor) {
        var white: CGFloat = 1
        color.getWhite(&white, alpha: nil)
        let style: UIUserInterfaceStyle = white < 0.5 ? .dark : .light
        if overrideUserInterfaceStyle != style {
            overrideUserInterfaceStyle = style
            refreshDynamicColors()
            rebuildCards()
        }
    }

    func configure(accounts: [MuseAccount], currentId: String, statuses: [String: MuseAccountStatus]) {
        self.accounts = accounts
        self.currentId = currentId
        self.statuses = statuses
        updateAddTitle()
        updateAddSubtitle()
        rebuildCards()
        setNeedsLayout()
    }

    private func refreshDynamicColors() {
        panel.backgroundColor = MuseTheme.sidebarBackground
        titleLabel.textColor = MuseTheme.textPrimary
        reloadButton.tintColor = MuseTheme.iconPrimary
        settingsButton.tintColor = MuseTheme.iconPrimary
        reloadButton.backgroundColor = MuseTheme.sidebarFill
        settingsButton.backgroundColor = MuseTheme.sidebarFill
        searchBox.backgroundColor = MuseTheme.sidebarFill
        searchIcon.tintColor = MuseTheme.iconSearch
        searchField.textColor = MuseTheme.textPrimary
        refreshSpinner.color = MuseTheme.iconPrimary
        refreshLabel.textColor = MuseTheme.textMuted
        searchField.attributedPlaceholder = NSAttributedString(
            string: "搜索账号或标签",
            attributes: [.foregroundColor: MuseTheme.textDim]
        )
        emptyLabel.textColor = MuseTheme.textDim
        addCard.backgroundColor = MuseTheme.cardBackground
        addCard.layer.borderColor = MuseTheme.cardBorder.resolvedColor(with: traitCollection).cgColor
        addCard.layer.shadowOpacity = traitCollection.userInterfaceStyle == .dark ? 0.0 : 0.10
        addPlus.tintColor = MuseTheme.blue
        updateAddTitle()
        addSub.textColor = MuseTheme.textMuted
        setNeedsLayout()
    }

    private func rebuildCards() {
        cards.forEach { $0.removeFromSuperview() }
        cards.removeAll()

        let keyword = (searchField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = accounts.filter { account in
            if keyword.isEmpty { return true }
            if account.name.lowercased().contains(keyword) { return true }
            if account.displayName.lowercased().contains(keyword) { return true }
            return account.tags.contains(where: { $0.lowercased().contains(keyword) })
        }

        for account in filtered {
            let card = MuseAccountCard(frame: .zero)
            card.configure(
                account: account,
                active: account.id == currentId,
                status: statuses[account.id] ?? .notOpened
            )
            card.onSelect = { [weak self] in self?.onSelectAccount?(account.id) }
            card.onMore = { [weak self] in self?.presentAccountMenu(for: account) }
            card.onLongPress = { [weak self] in self?.presentReorderMenu(for: account) }
            scrollView.addSubview(card)
            cards.append(card)
        }
        emptyLabel.isHidden = !filtered.isEmpty
        setNeedsLayout()
    }

    private var hostController: UIViewController? {
        var responder: UIResponder? = self
        while let current = responder {
            if let controller = current as? UIViewController { return controller }
            responder = current.next
        }
        return nil
    }

    private func presentAccountMenu(for account: MuseAccount) {
        let actions = [
            MuseSheetAction(title: "编辑资料", subtitle: nil, symbol: "pencil", destructive: false) { [weak self] in
                self?.onEdit?(account.id)
            },
            MuseSheetAction(title: "调整位置", subtitle: nil, symbol: "arrow.up.arrow.down", destructive: false) { [weak self] in
                self?.presentReorderMenu(for: account)
            },
            MuseSheetAction(title: "删除账号", subtitle: "同时清除该账号的隔离数据", symbol: "trash", destructive: true) { [weak self] in
                self?.onDelete?(account.id)
            },
        ]
        MuseSheetViewController.present(title: account.displayName, actions: actions, from: self)
    }

    private func presentReorderMenu(for account: MuseAccount) {
        let actions = [
            MuseSheetAction(title: "置顶", subtitle: nil, symbol: "arrow.up.to.line", destructive: false) { [weak self] in
                self?.onMove?(account.id, -100)
            },
            MuseSheetAction(title: "上移", subtitle: nil, symbol: "chevron.up", destructive: false) { [weak self] in
                self?.onMove?(account.id, -1)
            },
            MuseSheetAction(title: "下移", subtitle: nil, symbol: "chevron.down", destructive: false) { [weak self] in
                self?.onMove?(account.id, 1)
            },
            MuseSheetAction(title: "置底", subtitle: nil, symbol: "arrow.down.to.line", destructive: false) { [weak self] in
                self?.onMove?(account.id, 100)
            },
        ]
        MuseSheetViewController.present(title: account.displayName, actions: actions, from: self)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        dim.frame = bounds
        panelWidth = min(330, bounds.width * 0.88)
        let keepOffscreen = panel.layer.position.x < 0
        panel.frame = CGRect(x: 0, y: 0, width: panelWidth, height: bounds.height)
        if keepOffscreen {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.layer.position = CGPoint(x: -panelWidth / 2, y: panel.layer.position.y)
            CATransaction.commit()
        }

        let top = safeAreaInsets.top + 8
        let headerHeight: CGFloat = 30
        let buttonSize: CGFloat = 34
        let buttonY = top + (headerHeight - buttonSize) / 2
        titleLabel.frame = CGRect(x: 18, y: top, width: panelWidth - 110, height: headerHeight)
        settingsButton.frame = CGRect(x: panelWidth - 44, y: buttonY, width: buttonSize, height: buttonSize)
        reloadButton.frame = CGRect(x: panelWidth - 84, y: buttonY, width: buttonSize, height: buttonSize)

        searchBox.frame = CGRect(x: 14, y: top + 44, width: panelWidth - 28, height: 38)
        searchIcon.frame = CGRect(x: 12, y: 11, width: 16, height: 16)
        searchField.frame = CGRect(x: 36, y: 0, width: searchBox.bounds.width - 48, height: 38)

        let bottomSafe = safeAreaInsets.bottom
        let addHeight: CGFloat = 72
        let gap: CGFloat = 10
        let scrollTop = searchBox.frame.maxY + 10
        let topInset: CGFloat = isRefreshingList ? 44 : 0
        refreshHeader.frame = CGRect(x: 0, y: scrollTop - 44, width: panelWidth, height: 44)
        layoutRefreshHeader()
        if isRefreshingList {
            refreshHeader.frame.origin.y = scrollTop
            refreshHeader.alpha = 1
        }
        let scrollBottom = bounds.height - bottomSafe - 2
        let scrollHeight = max(0, scrollBottom - scrollTop)
        scrollView.frame = CGRect(x: 0, y: scrollTop, width: panelWidth, height: scrollHeight)

        for (index, card) in cards.enumerated() {
            card.frame = CGRect(
                x: 12,
                y: CGFloat(index) * (cardHeight + cardGap),
                width: panelWidth - 24,
                height: cardHeight
            )
        }
        let cardsHeight = cards.isEmpty ? 0 : CGFloat(cards.count) * (cardHeight + cardGap) - cardGap + 4
        let addY = (cards.isEmpty ? 58 : cardsHeight) + gap
        addCardNaturalY = scrollTop + addY + topInset
        addCardPinnedY = scrollBottom - addHeight
        addCardOverflows = addCardNaturalY + addHeight > scrollBottom
        addCard.frame = CGRect(
            x: 12,
            y: addCardOverflows ? addCardPinnedY : addCardNaturalY,
            width: panelWidth - 24,
            height: addHeight
        )
        if addCardOverflows {
            scrollView.contentSize = CGSize(width: panelWidth, height: cardsHeight)
            scrollView.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: addHeight + gap, right: 0)
        } else {
            scrollView.contentSize = CGSize(width: panelWidth, height: addY + addHeight + 2)
            scrollView.contentInset = UIEdgeInsets(top: topInset, left: 0, bottom: 0, right: 0)
        }
        scrollView.verticalScrollIndicatorInsets = UIEdgeInsets(
            top: topInset,
            left: 0,
            bottom: scrollView.contentInset.bottom,
            right: 0
        )
        emptyLabel.frame = CGRect(x: 0, y: 30, width: panelWidth, height: 24)
        layoutAddCard()
        layoutScrollFades()
        updateAddCardPosition()
        updateScrollFades()
        panel.bringSubviewToFront(addCard)
    }

    private func layoutScrollFades() {
        let fadeHeight: CGFloat = 18
        let colors = fadeColors()
        topFade.colors = colors.top
        bottomFade.colors = colors.bottom
        let height = min(fadeHeight, max(0, scrollView.bounds.height / 2))
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let bottomHeight = maxY > 2 ? height : min(8, height)
        fadeContainer.frame = scrollView.frame
        fadeContainer.isHidden = scrollView.bounds.height <= 0
        panel.bringSubviewToFront(fadeContainer)
        panel.bringSubviewToFront(addCard)
        panel.bringSubviewToFront(refreshHeader)
        topFade.frame = CGRect(x: 0, y: 0, width: fadeContainer.bounds.width, height: height)
        bottomFade.frame = CGRect(
            x: 0,
            y: max(0, fadeContainer.bounds.height - bottomHeight),
            width: fadeContainer.bounds.width,
            height: bottomHeight
        )
    }

    private func fadeColors() -> (top: [CGColor], bottom: [CGColor]) {
        let background = MuseTheme.sidebarBackground.resolvedColor(with: traitCollection)
        let clear = background.withAlphaComponent(0)
        return (
            [background.cgColor, clear.cgColor],
            [clear.cgColor, background.cgColor]
        )
    }

    private func updateScrollFades() {
        let offset = scrollView.contentOffset.y
        topFade.isHidden = offset <= 2
        let addCardVisible = scrollView.contentOffset.y + scrollView.bounds.height > addCard.frame.minY + 4
        bottomFade.isHidden = scrollView.contentSize.height <= 2 || addCardVisible
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateAddCardPosition()
        updateScrollFades()
        updatePullRefresh()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard !isRefreshingList else { return }
        let pull = max(0, -(scrollView.contentOffset.y + scrollView.adjustedContentInset.top))
        guard pull >= refreshThreshold else { return }
        beginListRefresh()
    }

    private func layoutRefreshHeader() {
        refreshLabel.textAlignment = .center
        refreshLabel.frame = CGRect(
            x: 0,
            y: isRefreshingList ? 22 : 12,
            width: panelWidth,
            height: 20
        )
        refreshSpinner.frame = CGRect(
            x: panelWidth / 2 - 10,
            y: 2,
            width: 20,
            height: 20
        )
    }

    private func updatePullRefresh() {
        let scrollTop = searchBox.frame.maxY + 10
        let baseY = scrollTop - 44
        if isRefreshingList {
            refreshHeader.frame.origin.y = scrollTop
            refreshHeader.alpha = 1
            return
        }
        let pull = max(0, -(scrollView.contentOffset.y + scrollView.adjustedContentInset.top))
        if pull <= 0.5 {
            refreshHeader.frame.origin.y = baseY
            refreshHeader.alpha = 0
            return
        }
        refreshHeader.frame.origin.y = baseY + min(pull, 44)
        refreshHeader.alpha = min(1, pull / 24)
        if pull >= refreshThreshold {
            refreshLabel.text = "松手刷新"
            if !refreshArmed {
                refreshArmed = true
                MuseHaptic.medium()
            }
        } else {
            refreshLabel.text = "下拉刷新"
            if pull < refreshThreshold - 8 {
                refreshArmed = false
            }
        }
    }

    private func beginListRefresh() {
        isRefreshingList = true
        refreshArmed = false
        listRefreshGeneration += 1
        let generation = listRefreshGeneration
        refreshLabel.text = "正在刷新…"
        refreshSpinner.startAnimating()
        let scrollTop = searchBox.frame.maxY + 10
        refreshHeader.frame.origin.y = scrollTop
        refreshHeader.alpha = 1
        scrollView.contentInset.top = 44
        layoutRefreshHeader()
        setNeedsLayout()
        if let onRefreshAll {
            onRefreshAll { [weak self] in
                guard let self, self.listRefreshGeneration == generation else { return }
                self.endListRefresh()
            }
        } else {
            onReload?()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, self.listRefreshGeneration == generation else { return }
                self.endListRefresh()
            }
        }
    }

    func setRefreshProgress(completed: Int, total: Int) {
        guard isRefreshingList else { return }
        refreshLabel.text = total > 0 ? "正在刷新 \(completed)/\(total)" : "正在刷新…"
    }

    private func endListRefresh() {
        listRefreshGeneration += 1
        isRefreshingList = false
        refreshSpinner.stopAnimating()
        refreshLabel.text = "下拉刷新"
        refreshHeader.frame.origin.y = searchBox.frame.maxY + 10 - 44
        refreshHeader.alpha = 0
        refreshArmed = false
        scrollView.contentInset.top = 0
        layoutRefreshHeader()
        setNeedsLayout()
    }

    private func updateAddCardPosition() {
        let offset = scrollView.contentOffset.y
        if addCardOverflows {
            let maxOffset = max(0,
                scrollView.contentSize.height
                    + scrollView.contentInset.bottom
                    - scrollView.bounds.height
            )
            let overscroll = offset - maxOffset
            if overscroll > 0.5 {
                addCard.frame.origin.y = addCardPinnedY - overscroll
            } else {
                addCard.frame.origin.y = addCardPinnedY
            }
            return
        }
        var y = addCardNaturalY - offset
        if y + addCard.bounds.height > scrollView.frame.maxY {
            y = scrollView.frame.maxY - addCard.bounds.height
        }
        addCard.frame.origin.y = y
    }

    private func updateAddSubtitle() {
        let loggedIn = accounts.filter { statuses[$0.id] == .loggedIn }.count
        let notLoggedIn = max(0, accounts.count - loggedIn)
        if accounts.isEmpty {
            addSub.isHidden = true
        } else if notLoggedIn == 0 {
            addSub.isHidden = false
            addSub.text = "已登录 \(loggedIn) 个"
        } else {
            addSub.isHidden = false
            addSub.text = "已登录 \(loggedIn) 个 · 未登录 \(notLoggedIn) 个"
        }
    }

    private func updateAddTitle() {
        addTitle.text = "添加 Muse 账号"
    }

    private func layoutAddCard() {
        let height = addCard.bounds.height
        addCard.layer.shadowPath = UIBezierPath(
            roundedRect: addCard.bounds, cornerRadius: 22
        ).cgPath

        let plusSize: CGFloat = 36
        addCircle.frame = CGRect(
            x: 12, y: (height - plusSize) / 2,
            width: plusSize, height: plusSize
        )
        addPlus.frame = CGRect(
            x: addCircle.frame.midX - 8, y: addCircle.frame.midY - 8,
            width: 16, height: 16
        )

        let textX: CGFloat = 66
        let textWidth = max(0, addCard.bounds.width - textX - 12)
        if addSub.isHidden {
            addTitle.frame = CGRect(x: textX, y: (height - 20) / 2, width: textWidth, height: 20)
            addSub.frame = .zero
        } else {
            let blockHeight: CGFloat = 40
            let top = (height - blockHeight) / 2
            addTitle.frame = CGRect(x: textX, y: top, width: textWidth, height: 20)
            addSub.frame = CGRect(x: textX, y: top + 22, width: textWidth, height: 18)
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshDynamicColors()
        rebuildCards()
        layoutScrollFades()
    }

    @objc private func dimTapped() { onClose?() }
    @objc private func reloadTapped() { onReload?() }
    @objc private func settingsTapped() {
        onSettings?()
    }
    @objc private func addTapped() { onAdd?() }
    @objc private func searchChanged() { rebuildCards() }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    func show(animated: Bool) {
        animationGeneration += 1
        isHidden = false
        isUserInteractionEnabled = true
        layoutIfNeeded()
        let width = panelWidth
        let centerY = panel.layer.position.y

        panel.layer.removeAllAnimations()
        dim.layer.removeAllAnimations()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.layer.position = CGPoint(x: width / 2, y: centerY)
        dim.layer.opacity = 1
        CATransaction.commit()

        guard animated else { return }
        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = -width / 2
        move.toValue = width / 2
        move.duration = 0.26
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        panel.layer.add(move, forKey: "muse.drawer.show")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.20
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        dim.layer.add(fade, forKey: "muse.scrim.show")
    }

    func hide(animated: Bool) {
        guard !isHidden else { return }
        animationGeneration += 1
        let generation = animationGeneration
        isUserInteractionEnabled = false

        if !animated {
            isHidden = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            panel.layer.position = CGPoint(x: panelWidth / 2, y: panel.layer.position.y)
            dim.layer.opacity = 1
            CATransaction.commit()
            return
        }

        let width = panelWidth
        let fromX = (panel.layer.presentation()?.position.x) ?? (width / 2)
        let fromOpacity = (dim.layer.presentation()?.opacity) ?? Float(dim.layer.opacity)

        panel.layer.removeAllAnimations()
        dim.layer.removeAllAnimations()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        panel.layer.position = CGPoint(x: -width / 2, y: panel.layer.position.y)
        dim.layer.opacity = 0
        CATransaction.commit()

        let move = CABasicAnimation(keyPath: "position.x")
        move.fromValue = fromX
        move.toValue = -width / 2
        move.duration = 0.22
        move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        panel.layer.add(move, forKey: "muse.drawer.hide")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = fromOpacity
        fade.toValue = 0
        fade.duration = 0.22
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        dim.layer.add(fade, forKey: "muse.scrim.hide")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, generation == self.animationGeneration else { return }
            self.isHidden = true
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.panel.layer.position = CGPoint(x: self.panelWidth / 2, y: self.panel.layer.position.y)
            self.dim.layer.opacity = 1
            CATransaction.commit()
        }
    }
}

extension MuseAccountStatus {
    struct PillStyle {
        let fg: UIColor
        let bg: UIColor?
        let outline: Bool
        let spinner: Bool
    }

    static func pillStyle(for status: MuseAccountStatus) -> PillStyle {
        switch status {
        case .loggedIn:
            return PillStyle(fg: MuseTheme.greenText, bg: MuseTheme.greenPill, outline: false, spinner: false)
        case .loading:
            return PillStyle(fg: MuseTheme.blueText, bg: MuseTheme.bluePill, outline: false, spinner: true)
        case .pendingRestore:
            return PillStyle(fg: MuseTheme.blueText, bg: nil, outline: true, spinner: false)
        case .loggedOut:
            return PillStyle(fg: MuseTheme.grayText, bg: MuseTheme.grayPill, outline: false, spinner: false)
        case .notOpened:
            return PillStyle(fg: MuseTheme.grayText, bg: nil, outline: true, spinner: false)
        case .failed:
            return PillStyle(fg: MuseTheme.redText, bg: MuseTheme.redPill, outline: false, spinner: false)
        case .expired:
            return PillStyle(fg: MuseTheme.orangeText, bg: MuseTheme.orangePill, outline: false, spinner: false)
        case .hibernated:
            return PillStyle(fg: MuseTheme.purpleText, bg: MuseTheme.purplePill, outline: false, spinner: false)
        }
    }

    var museText: String {
        switch self {
        case .notOpened: return "未打开"
        case .pendingRestore: return "待恢复"
        case .loading: return "加载中…"
        case .failed: return "加载失败"
        case .loggedIn: return "已登录"
        case .loggedOut: return "已打开 · 未登录"
        case .expired: return "登录已过期"
        case .hibernated: return "休眠"
        }
    }

    var museColor: UIColor {
        switch self {
        case .notOpened: return MuseTheme.dotOff
        case .pendingRestore: return MuseTheme.blue
        case .loading: return MuseTheme.blue
        case .failed: return MuseTheme.red
        case .loggedIn: return MuseTheme.green
        case .loggedOut: return MuseTheme.dotOff
        case .expired: return MuseTheme.orange
        case .hibernated: return MuseTheme.purple
        }
    }
}


enum MusePressFeedback {
    static func attach(to control: UIControl, scale: CGFloat = 0.97, shadow: Bool = true) {
        var idleOpacity = control.layer.shadowOpacity
        var idleRadius = control.layer.shadowRadius
        if shadow {
            control.layer.shadowColor = UIColor.black.cgColor
            control.layer.shadowOffset = CGSize(width: 0, height: 2)
            if idleOpacity == 0 { idleOpacity = 0.08 }
            if idleRadius == 0 { idleRadius = 5 }
            control.layer.shadowOpacity = idleOpacity
            control.layer.shadowRadius = idleRadius
        }
        let baseTransform = control.transform

        control.addAction(UIAction { [weak control] _ in
            guard let control, control.isEnabled else { return }
            MuseHaptic.light()
            UIView.animate(
                withDuration: 0.12,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                control.transform = baseTransform.scaledBy(x: scale, y: scale)
                if shadow {
                    control.layer.shadowOpacity = idleOpacity * 0.25
                    control.layer.shadowRadius = max(1, idleRadius * 0.35)
                }
            }
        }, for: .touchDown)

        let restore: (UIControl) -> Void = { control in
            UIView.animate(
                withDuration: 0.16,
                delay: 0,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                control.transform = baseTransform
                if shadow {
                    control.layer.shadowOpacity = idleOpacity
                    control.layer.shadowRadius = idleRadius
                }
            }
        }
        for event in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit] {
            control.addAction(UIAction { [weak control] _ in
                guard let control else { return }
                restore(control)
            }, for: event)
        }
    }
}
