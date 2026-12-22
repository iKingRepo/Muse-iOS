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

        pill.layer.cornerRadius = 12
        pill.clipsToBounds = true
        pillDot.layer.cornerRadius = 3.5
        pillSpinner.hidesWhenStopped = true
        pillSpinner.transform = CGAffineTransform(scaleX: 0.55, y: 0.55)
        pillLabel.font = .systemFont(ofSize: 12, weight: .semibold)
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

        for label in [freeTitle, freeSub, extraTitle, extraSub] {
            label.font = .systemFont(ofSize: 11, weight: .regular)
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
            freeValue.text = "已使用 \(pct)%"
            let color = quotaColor(pct)
            freeValue.textColor = color
            freeFill.backgroundColor = color
            freeSub.text = account.quotaResetText ?? "—"
            freeSub.textColor = MuseTheme.textMuted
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
            extraSub.textColor = MuseTheme.textMuted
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
        let pillWidth = min(140, max(58, pillTextWidth + 30))
        let pillX = min(moreButton.frame.minX - 6 - pillWidth, nameX + nameWidth + 8)
        pill.frame = CGRect(x: pillX, y: 15, width: pillWidth, height: 24)
        pillDot.frame = CGRect(x: 7, y: 8.5, width: 7, height: 7)
        pillSpinner.center = CGPoint(x: 10.5, y: 12)
        pillLabel.frame = CGRect(x: 18, y: 3, width: max(0, pillWidth - 22), height: 18)

        let top: CGFloat = 56
        let dividerX = w * 0.48
        let leftX: CGFloat = 12
        let leftW = max(60, dividerX - leftX - 10)
        let rightX = dividerX + 12
        let rightW = max(60, w - 12 - rightX)
        let barY = h - 16
        let barH: CGFloat = 6

        freeTitle.frame = CGRect(x: leftX, y: top, width: leftW, height: 15)
        freeValue.frame = CGRect(x: leftX, y: top + 11, width: leftW, height: 21)
        freeSub.frame = CGRect(x: leftX, y: top + 33, width: leftW, height: 15)
        freeTrack.frame = CGRect(x: leftX, y: barY, width: leftW, height: barH)
        let freeWidth = freePercent > 0 ? max(6, leftW * CGFloat(freePercent) / 100.0) : 0
        freeFill.frame = CGRect(x: leftX, y: barY, width: freeWidth, height: barH)

        divider.frame = CGRect(x: dividerX, y: top, width: 1, height: h - 24)

        extraTitle.frame = CGRect(x: rightX, y: top, width: rightW, height: 15)
        extraValue.frame = CGRect(x: rightX, y: top + 11, width: rightW, height: 21)
        extraSub.frame = CGRect(x: rightX, y: top + 33, width: rightW, height: 15)
        extraTrack.frame = CGRect(x: rightX, y: barY, width: rightW, height: barH)
        let extraWidth = extraPercent > 0 ? max(6, rightW * CGFloat(extraPercent) / 100.0) : 0
        extraFill.frame = CGRect(x: rightX, y: barY, width: extraWidth, height: barH)
    }

    @objc private func selectTapped() { onSelect?() }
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

final class MuseSidebarView: UIView, UITextFieldDelegate {
    var onClose: (() -> Void)?
    var onReload: (() -> Void)?
    var onSelectAccount: ((String) -> Void)?
    var onAdd: (() -> Void)?
    var onEdit: ((String) -> Void)?
    var onDelete: ((String) -> Void)?
    var onMove: ((String, Int) -> Void)?

    private let dim = UIControl()
    private let panel = UIView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let collapseButton = UIButton(type: .system)
    private let reloadButton = UIButton(type: .system)
    private let searchBox = UIView()
    private let searchIcon = UIImageView()
    private let searchField = UITextField()
    private let scrollView = UIScrollView()
    private let emptyLabel = UILabel()
    private let addCard = UIControl()
    private let addDash = CAShapeLayer()
    private let addCircle = UIView()
    private let addPlus = UIImageView()
    private let addTitle = UILabel()
    private let addSub = UILabel()
    private let footerLabel = UILabel()

    private let cardHeight: CGFloat = 120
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

        subtitleLabel.textColor = MuseTheme.textMuted
        subtitleLabel.font = .systemFont(ofSize: 12)
        panel.addSubview(subtitleLabel)

        configureHeaderButton(collapseButton, symbol: "chevron.left", pointSize: 15, action: #selector(closeTapped))
        panel.addSubview(collapseButton)
        configureHeaderButton(reloadButton, symbol: "arrow.clockwise", pointSize: 14, action: #selector(reloadTapped))
        panel.addSubview(reloadButton)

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

        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = true
        scrollView.clipsToBounds = true
        panel.addSubview(scrollView)

        emptyLabel.text = "没有匹配的账号"
        emptyLabel.textColor = MuseTheme.textDim
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textAlignment = .center
        scrollView.addSubview(emptyLabel)

        addCard.backgroundColor = MuseTheme.cardBackground
        addCard.layer.cornerRadius = 16
        addDash.fillColor = UIColor.clear.cgColor
        addDash.lineWidth = 1.4
        addDash.lineDashPattern = [6, 5]
        addDash.strokeColor = MuseTheme.cardBorder.resolvedColor(with: traitCollection).cgColor
        addCard.layer.addSublayer(addDash)
        addCard.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        panel.addSubview(addCard)

        addCircle.backgroundColor = MuseTheme.blue.withAlphaComponent(0.14)
        addCircle.layer.cornerRadius = 18
        addCircle.isUserInteractionEnabled = false
        addCard.addSubview(addCircle)

        addPlus.image = UIImage(
            systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        )
        addPlus.tintColor = MuseTheme.blue
        addPlus.isUserInteractionEnabled = false
        addCard.addSubview(addPlus)

        addTitle.text = "添加 Muse 账号"
        addTitle.textColor = MuseTheme.textPrimary
        addTitle.font = .systemFont(ofSize: 14, weight: .semibold)
        addCard.addSubview(addTitle)

        addSub.text = "独立容器 · 无痕登录"
        addSub.textColor = MuseTheme.textMuted
        addSub.font = .systemFont(ofSize: 11)
        addCard.addSubview(addSub)

        footerLabel.text = "Muse 多账号 · Cookie 与缓存相互隔离"
        footerLabel.textColor = MuseTheme.textDim
        footerLabel.font = .systemFont(ofSize: 10.5)
        footerLabel.textAlignment = .center
        panel.addSubview(footerLabel)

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
        subtitleLabel.text = "\(accounts.count) 个账号 · 相互隔离"
        rebuildCards()
        setNeedsLayout()
    }

    private func refreshDynamicColors() {
        panel.backgroundColor = MuseTheme.sidebarBackground
        titleLabel.textColor = MuseTheme.textPrimary
        subtitleLabel.textColor = MuseTheme.textMuted
        collapseButton.tintColor = MuseTheme.iconPrimary
        reloadButton.tintColor = MuseTheme.iconPrimary
        collapseButton.backgroundColor = MuseTheme.sidebarFill
        reloadButton.backgroundColor = MuseTheme.sidebarFill
        searchBox.backgroundColor = MuseTheme.sidebarFill
        searchIcon.tintColor = MuseTheme.iconSearch
        searchField.textColor = MuseTheme.textPrimary
        searchField.attributedPlaceholder = NSAttributedString(
            string: "搜索账号或标签",
            attributes: [.foregroundColor: MuseTheme.textDim]
        )
        emptyLabel.textColor = MuseTheme.textDim
        addCard.backgroundColor = MuseTheme.cardBackground
        addDash.strokeColor = MuseTheme.cardBorder.resolvedColor(with: traitCollection).cgColor
        addPlus.tintColor = MuseTheme.blue
        addTitle.textColor = MuseTheme.textPrimary
        addSub.textColor = MuseTheme.textMuted
        footerLabel.textColor = MuseTheme.textDim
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
        guard let host = hostController else { return }
        let sheet = UIAlertController(title: account.displayName, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "编辑资料", style: .default) { [weak self] _ in
            self?.onEdit?(account.id)
        })
        sheet.addAction(UIAlertAction(title: "调整位置", style: .default) { [weak self] _ in
            self?.presentReorderMenu(for: account)
        })
        sheet.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            self?.onDelete?(account.id)
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = self
            popover.sourceRect = CGRect(x: panelWidth - 40, y: 120, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        host.present(sheet, animated: true)
    }

    private func presentReorderMenu(for account: MuseAccount) {
        guard let host = hostController else { return }
        let sheet = UIAlertController(title: account.displayName, message: "调整位置", preferredStyle: .actionSheet)
        let actions: [(String, Int)] = [
            ("置顶", -100),
            ("上移", -1),
            ("下移", 1),
            ("置底", 100),
        ]
        for (title, direction) in actions {
            sheet.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
                self?.onMove?(account.id, direction)
            })
        }
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = self
            popover.sourceRect = CGRect(x: panelWidth / 2, y: bounds.midY, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        host.present(sheet, animated: true)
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
        titleLabel.frame = CGRect(x: 18, y: top, width: panelWidth - 110, height: 30)
        subtitleLabel.frame = CGRect(x: 18, y: top + 33, width: panelWidth - 110, height: 16)
        collapseButton.frame = CGRect(x: panelWidth - 44, y: top + 4, width: 34, height: 34)
        reloadButton.frame = CGRect(x: panelWidth - 84, y: top + 4, width: 34, height: 34)

        searchBox.frame = CGRect(x: 14, y: top + 62, width: panelWidth - 28, height: 38)
        searchIcon.frame = CGRect(x: 12, y: 11, width: 16, height: 16)
        searchField.frame = CGRect(x: 36, y: 0, width: searchBox.bounds.width - 48, height: 38)

        let bottomSafe = safeAreaInsets.bottom
        footerLabel.frame = CGRect(x: 12, y: bounds.height - bottomSafe - 26, width: panelWidth - 24, height: 16)

        let addHeight: CGFloat = 68
        addCard.frame = CGRect(
            x: 14,
            y: footerLabel.frame.minY - 8 - addHeight,
            width: panelWidth - 28,
            height: addHeight
        )
        layoutAddCard()

        let scrollTop = searchBox.frame.maxY + 10
        let scrollBottom = addCard.frame.minY - 8
        scrollView.frame = CGRect(x: 0, y: scrollTop, width: panelWidth, height: max(0, scrollBottom - scrollTop))

        for (index, card) in cards.enumerated() {
            card.frame = CGRect(
                x: 12,
                y: CGFloat(index) * (cardHeight + cardGap),
                width: panelWidth - 24,
                height: cardHeight
            )
        }
        let contentHeight = cards.isEmpty ? 0 : CGFloat(cards.count) * (cardHeight + cardGap) - cardGap + 4
        scrollView.contentSize = CGSize(width: panelWidth, height: contentHeight)
        emptyLabel.frame = CGRect(x: 0, y: 30, width: panelWidth, height: 24)
    }

    private func layoutAddCard() {
        addDash.frame = addCard.bounds
        let rect = addCard.bounds.insetBy(dx: 1, dy: 1)
        addDash.path = UIBezierPath(roundedRect: rect, cornerRadius: 15).cgPath

        addCircle.frame = CGRect(x: 12, y: (addCard.bounds.height - 36) / 2, width: 36, height: 36)
        addPlus.frame = CGRect(x: addCircle.frame.midX - 8, y: addCircle.frame.midY - 8, width: 16, height: 16)
        let textX: CGFloat = 58
        let textWidth = max(0, addCard.bounds.width - textX - 10)
        addTitle.frame = CGRect(x: textX, y: 14, width: textWidth, height: 20)
        addSub.frame = CGRect(x: textX, y: 34, width: textWidth, height: 18)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshDynamicColors()
        rebuildCards()
    }

    @objc private func dimTapped() { onClose?() }
    @objc private func closeTapped() { onClose?() }
    @objc private func reloadTapped() { onReload?() }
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
