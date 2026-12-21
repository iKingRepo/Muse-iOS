import UIKit

final class MuseAvatarTile: UIView {
    private let label = UILabel()
    private let dot = UIView()
    private var isActiveTile = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        clipsToBounds = true
        label.textAlignment = .center
        label.textColor = MuseTheme.blue
        addSubview(label)
        addSubview(dot)
        dot.isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(account: MuseAccount, size: CGFloat, showsDot: Bool, active: Bool) {
        isActiveTile = active
        label.text = account.displayAvatar
        let base = UIFont.systemFont(ofSize: size * 0.5, weight: .bold)
        if let descriptor = base.fontDescriptor.withSymbolicTraits(.traitItalic) {
            label.font = UIFont(descriptor: descriptor, size: size * 0.5)
        } else {
            label.font = base
        }
        layer.cornerRadius = size * 0.28
        dot.isHidden = !showsDot
        dot.backgroundColor = account.lastURL != nil ? MuseTheme.green : MuseTheme.dotOff
        refreshBorder()
        setNeedsLayout()
    }

    private func refreshBorder() {
        layer.borderWidth = isActiveTile ? 2 : 0
        layer.borderColor = isActiveTile
            ? MuseTheme.blue.resolvedColor(with: traitCollection).cgColor
            : UIColor.clear.cgColor
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds
        let diameter: CGFloat = 9
        dot.layer.cornerRadius = diameter / 2
        dot.frame = CGRect(
            x: bounds.width - diameter - 1,
            y: bounds.height - diameter - 1,
            width: diameter,
            height: diameter
        )
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshBorder()
    }
}

final class MuseRailView: UIView {
    var onMenu: (() -> Void)?
    var onSelectAccount: ((String) -> Void)?
    var onAdd: (() -> Void)?

    private let menuButton = UIButton(type: .system)
    private let scrollView = UIScrollView()
    private let addButton = UIButton(type: .system)
    private let addDash = CAShapeLayer()
    private var tiles: [(tile: MuseAvatarTile, id: String)] = []
    private var accounts: [MuseAccount] = []
    private var currentId = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = MuseTheme.railBackground

        menuButton.setImage(
            UIImage(systemName: "line.3.horizontal", withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)),
            for: .normal
        )
        menuButton.tintColor = MuseTheme.iconPrimary
        menuButton.addTarget(self, action: #selector(menuTapped), for: .touchUpInside)
        addSubview(menuButton)

        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceVertical = false
        addSubview(scrollView)

        addButton.setImage(
            UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)),
            for: .normal
        )
        addButton.tintColor = MuseTheme.blue
        addButton.layer.addSublayer(addDash)
        addDash.fillColor = UIColor.clear.cgColor
        addDash.lineWidth = 1.3
        addDash.lineDashPattern = [4, 4]
        addButton.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        addSubview(addButton)

        refreshLayerColors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(accounts: [MuseAccount], currentId: String) {
        self.accounts = accounts
        self.currentId = currentId
        tiles.forEach { $0.tile.removeFromSuperview() }
        tiles.removeAll()

        for account in accounts {
            let tile = MuseAvatarTile(frame: .zero)
            tile.configure(account: account, size: 40, showsDot: true, active: account.id == currentId)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tileTapped(_:)))
            tile.addGestureRecognizer(tap)
            tile.isUserInteractionEnabled = true
            scrollView.addSubview(tile)
            tiles.append((tile, account.id))
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        menuButton.frame = CGRect(x: 8, y: 8, width: 40, height: 40)
        addButton.frame = CGRect(x: 8, y: bounds.height - 48, width: 40, height: 40)
        scrollView.frame = CGRect(x: 0, y: 56, width: 56, height: max(0, bounds.height - 112))
        for (index, item) in tiles.enumerated() {
            item.tile.frame = CGRect(x: 8, y: 6 + CGFloat(index) * 50, width: 40, height: 40)
        }
        scrollView.contentSize = CGSize(width: 56, height: max(0, 12 + CGFloat(tiles.count) * 50))
        layoutAddDash()
    }

    private func layoutAddDash() {
        addDash.frame = addButton.bounds
        let rect = addButton.bounds.insetBy(dx: 1, dy: 1)
        addDash.path = UIBezierPath(roundedRect: rect, cornerRadius: 12).cgPath
    }

    private func refreshLayerColors() {
        addDash.strokeColor = MuseTheme.addStroke.resolvedColor(with: traitCollection).cgColor
        addButton.layer.borderWidth = 0
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshLayerColors()
        setNeedsLayout()
    }

    @objc private func menuTapped() { onMenu?() }
    @objc private func addTapped() { onAdd?() }

    @objc private func tileTapped(_ gesture: UITapGestureRecognizer) {
        guard let tapped = gesture.view,
              let item = tiles.first(where: { $0.tile === tapped }) else { return }
        onSelectAccount?(item.id)
    }
}

final class MuseAccountRow: UIView, UIGestureRecognizerDelegate {
    var onSelect: (() -> Void)?
    var onEdit: (() -> Void)?
    var onDelete: (() -> Void)?
    var onLongPress: (() -> Void)?

    private let avatar = MuseAvatarTile(frame: .zero)
    private let nameLabel = UILabel()
    private let statusDot = UIView()
    private let statusLabel = UILabel()
    private let editButton = UIButton(type: .system)
    private let renameButton = UIButton(type: .system)
    private let deleteButton = UIButton(type: .system)
    private let activeBar = UIView()
    private var accountId = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 14
        addSubview(activeBar)
        activeBar.layer.cornerRadius = 1.5
        addSubview(avatar)

        nameLabel.textColor = MuseTheme.textPrimary
        nameLabel.font = .systemFont(ofSize: 15.5, weight: .bold)
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        statusDot.layer.cornerRadius = 3.5
        addSubview(statusDot)

        statusLabel.textColor = MuseTheme.textMuted
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.lineBreakMode = .byTruncatingTail
        addSubview(statusLabel)

        configure(button: editButton, symbol: "gearshape", action: #selector(editTapped))
        configure(button: renameButton, symbol: "pencil", action: #selector(renameTapped))
        configure(button: deleteButton, symbol: "trash", action: #selector(deleteTapped))
        addSubview(editButton)
        addSubview(renameButton)
        addSubview(deleteButton)

        let tap = UITapGestureRecognizer(target: self, action: #selector(selectTapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        let long = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
        long.minimumPressDuration = 0.45
        long.delegate = self
        addGestureRecognizer(long)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func configure(button: UIButton, symbol: String, action: Selector) {
        button.setImage(
            UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)),
            for: .normal
        )
        button.tintColor = MuseTheme.iconPrimary
        button.addTarget(self, action: action, for: .touchUpInside)
    }

    func configure(account: MuseAccount, active: Bool) {
        accountId = account.id
        avatar.configure(account: account, size: 40, showsDot: false, active: false)
        nameLabel.text = account.name
        let opened = account.lastURL != nil
        statusLabel.text = opened ? "已打开" : "未登录"
        statusDot.backgroundColor = opened ? MuseTheme.green : MuseTheme.dotOff
        activeBar.isHidden = !active
        activeBar.backgroundColor = MuseTheme.blue
        backgroundColor = active ? MuseTheme.rowActive : .clear
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        activeBar.frame = CGRect(x: 0, y: 14, width: 3, height: bounds.height - 28)
        avatar.frame = CGRect(x: 12, y: 12, width: 40, height: 40)

        let buttonSize: CGFloat = 30
        let spacing: CGFloat = 4
        let rightX = bounds.width - 8 - buttonSize
        deleteButton.frame = CGRect(x: rightX, y: (bounds.height - buttonSize) / 2, width: buttonSize, height: buttonSize)
        renameButton.frame = CGRect(x: deleteButton.frame.minX - spacing - buttonSize, y: (bounds.height - buttonSize) / 2, width: buttonSize, height: buttonSize)
        editButton.frame = CGRect(x: renameButton.frame.minX - spacing - buttonSize, y: (bounds.height - buttonSize) / 2, width: buttonSize, height: buttonSize)

        let infoX: CGFloat = 62
        let infoWidth = max(0, editButton.frame.minX - 8 - infoX)
        nameLabel.frame = CGRect(x: infoX, y: 13, width: infoWidth, height: 20)
        statusDot.frame = CGRect(x: infoX, y: 40, width: 7, height: 7)
        statusLabel.frame = CGRect(x: infoX + 12, y: 34, width: max(0, infoWidth - 12), height: 18)
    }

    @objc private func selectTapped() { onSelect?() }
    @objc private func editTapped() { onEdit?() }
    @objc private func renameTapped() { onEdit?() }
    @objc private func deleteTapped() { onDelete?() }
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
    private let footerIcon = UIImageView()
    private let footerLabel = UILabel()

    private var panelWidth: CGFloat = 274
    private var animationGeneration = 0
    private var accounts: [MuseAccount] = []
    private var currentId = ""
    private var rows: [MuseAccountRow] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false

        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.addTarget(self, action: #selector(dimTapped), for: .touchUpInside)
        addSubview(dim)

        panel.backgroundColor = .systemBackground
        panel.clipsToBounds = true
        addSubview(panel)

        titleLabel.text = "Muse 账号"
        titleLabel.textColor = MuseTheme.textPrimary
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        panel.addSubview(titleLabel)

        subtitleLabel.textColor = MuseTheme.textMuted
        subtitleLabel.font = .systemFont(ofSize: 13)
        panel.addSubview(subtitleLabel)

        collapseButton.setImage(
            UIImage(systemName: "chevron.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)),
            for: .normal
        )
        collapseButton.tintColor = MuseTheme.iconPrimary
        collapseButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        panel.addSubview(collapseButton)

        reloadButton.setImage(
            UIImage(systemName: "arrow.clockwise", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)),
            for: .normal
        )
        reloadButton.tintColor = MuseTheme.iconPrimary
        reloadButton.addTarget(self, action: #selector(reloadTapped), for: .touchUpInside)
        panel.addSubview(reloadButton)

        searchBox.backgroundColor = MuseTheme.inputBackground
        searchBox.layer.cornerRadius = 12
        searchBox.layer.borderWidth = 1
        searchBox.layer.borderColor = MuseTheme.line.resolvedColor(with: traitCollection).cgColor
        panel.addSubview(searchBox)

        searchIcon.image = UIImage(
            systemName: "magnifyingglass",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        )
        searchIcon.tintColor = MuseTheme.iconSearch
        searchBox.addSubview(searchIcon)

        searchField.textColor = MuseTheme.textPrimary
        searchField.font = .systemFont(ofSize: 15)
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
        panel.addSubview(scrollView)

        emptyLabel.text = "没有匹配的账号"
        emptyLabel.textColor = MuseTheme.textDim
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textAlignment = .center
        scrollView.addSubview(emptyLabel)

        addCard.backgroundColor = MuseTheme.addBackground
        addCard.layer.cornerRadius = 14
        addDash.fillColor = UIColor.clear.cgColor
        addDash.lineWidth = 1.3
        addDash.lineDashPattern = [5, 4]
        addDash.strokeColor = MuseTheme.addStroke.resolvedColor(with: traitCollection).cgColor
        addCard.layer.addSublayer(addDash)
        addCard.addTarget(self, action: #selector(addTapped), for: .touchUpInside)
        panel.addSubview(addCard)

        addCircle.backgroundColor = MuseTheme.blue.withAlphaComponent(0.16)
        addCircle.layer.cornerRadius = 18
        addCard.addSubview(addCircle)

        addPlus.image = UIImage(
            systemName: "plus",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        )
        addPlus.tintColor = MuseTheme.blue
        addCard.addSubview(addPlus)

        addTitle.text = "添加 Muse 账号"
        addTitle.textColor = MuseTheme.textPrimary
        addTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        addCard.addSubview(addTitle)

        addSub.text = "新开一个独立无痕的 muse.ai 页面"
        addSub.textColor = MuseTheme.textMuted
        addSub.font = .systemFont(ofSize: 12)
        addSub.numberOfLines = 2
        addCard.addSubview(addSub)

        footerIcon.image = UIImage(
            systemName: "checkmark.shield",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .medium)
        )
        footerIcon.tintColor = MuseTheme.textDim
        panel.addSubview(footerIcon)

        footerLabel.text = "每个账号使用完全隔离的存储环境，登录后状态持久保留，账号之间互不串数据。"
        footerLabel.textColor = MuseTheme.textMuted
        footerLabel.font = .systemFont(ofSize: 11.5)
        footerLabel.numberOfLines = 2
        panel.addSubview(footerLabel)

        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applyBackgroundColor(_ color: UIColor) {
        panel.backgroundColor = color
        var white: CGFloat = 1
        color.getWhite(&white, alpha: nil)
        let style: UIUserInterfaceStyle = white < 0.5 ? .dark : .light
        if overrideUserInterfaceStyle != style {
            overrideUserInterfaceStyle = style
            refreshDynamicColors()
            rebuildRows()
        }
    }

    func configure(accounts: [MuseAccount], currentId: String) {
        self.accounts = accounts
        self.currentId = currentId
        subtitleLabel.text = "\(accounts.count) 个账号 · 相互隔离"
        rebuildRows()
        setNeedsLayout()
    }

    private func refreshDynamicColors() {
        titleLabel.textColor = MuseTheme.textPrimary
        subtitleLabel.textColor = MuseTheme.textMuted
        collapseButton.tintColor = MuseTheme.iconPrimary
        reloadButton.tintColor = MuseTheme.iconPrimary
        searchBox.backgroundColor = MuseTheme.inputBackground
        searchBox.layer.borderColor = MuseTheme.line.resolvedColor(with: traitCollection).cgColor
        searchIcon.tintColor = MuseTheme.iconSearch
        searchField.textColor = MuseTheme.textPrimary
        searchField.attributedPlaceholder = NSAttributedString(
            string: "搜索账号或标签",
            attributes: [.foregroundColor: MuseTheme.textDim]
        )
        emptyLabel.textColor = MuseTheme.textDim
        addCard.backgroundColor = MuseTheme.addBackground
        addDash.strokeColor = MuseTheme.addStroke.resolvedColor(with: traitCollection).cgColor
        addPlus.tintColor = MuseTheme.blue
        addTitle.textColor = MuseTheme.textPrimary
        addSub.textColor = MuseTheme.textMuted
        footerIcon.tintColor = MuseTheme.textDim
        footerLabel.textColor = MuseTheme.textMuted
        setNeedsLayout()
    }

    private func rebuildRows() {
        rows.forEach { $0.removeFromSuperview() }
        rows.removeAll()

        let keyword = (searchField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = accounts.filter { account in
            if keyword.isEmpty { return true }
            if account.name.lowercased().contains(keyword) { return true }
            return account.tags.contains(where: { $0.lowercased().contains(keyword) })
        }

        for account in filtered {
            let row = MuseAccountRow(frame: .zero)
            row.configure(account: account, active: account.id == currentId)
            row.onSelect = { [weak self] in self?.onSelectAccount?(account.id) }
            row.onEdit = { [weak self] in self?.onEdit?(account.id) }
            row.onDelete = { [weak self] in self?.onDelete?(account.id) }
            row.onLongPress = { [weak self] in self?.presentReorderMenu(for: account) }
            scrollView.addSubview(row)
            rows.append(row)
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

    private func presentReorderMenu(for account: MuseAccount) {
        guard let host = hostController else { return }
        let sheet = UIAlertController(title: account.name, message: "调整位置", preferredStyle: .actionSheet)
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
        panelWidth = min(274, bounds.width * 0.82)
        panel.frame = CGRect(x: 0, y: 0, width: panelWidth, height: bounds.height)

        let top = safeAreaInsets.top + 14
        titleLabel.frame = CGRect(x: 16, y: top, width: panelWidth - 96, height: 28)
        subtitleLabel.frame = CGRect(x: 16, y: top + 30, width: panelWidth - 96, height: 18)
        collapseButton.frame = CGRect(x: panelWidth - 44, y: top - 2, width: 36, height: 36)
        reloadButton.frame = CGRect(x: panelWidth - 82, y: top - 2, width: 36, height: 36)

        searchBox.frame = CGRect(x: 14, y: top + 56, width: panelWidth - 28, height: 42)
        searchIcon.frame = CGRect(x: 12, y: 13, width: 16, height: 16)
        searchField.frame = CGRect(x: 36, y: 0, width: searchBox.bounds.width - 48, height: 42)

        let bottomSafe = safeAreaInsets.bottom
        let footerY = bounds.height - bottomSafe - 46
        footerIcon.frame = CGRect(x: 16, y: footerY + 2, width: 13, height: 13)
        footerLabel.frame = CGRect(x: 34, y: footerY, width: panelWidth - 46, height: 38)

        let addHeight: CGFloat = 74
        addCard.frame = CGRect(x: 14, y: footerY - 12 - addHeight, width: panelWidth - 28, height: addHeight)
        layoutAddCard()

        let scrollTop = searchBox.frame.maxY + 8
        let scrollBottom = addCard.frame.minY - 8
        scrollView.frame = CGRect(x: 0, y: scrollTop, width: panelWidth, height: max(0, scrollBottom - scrollTop))

        for (index, row) in rows.enumerated() {
            row.frame = CGRect(x: 10, y: CGFloat(index) * 66, width: panelWidth - 20, height: 64)
        }
        scrollView.contentSize = CGSize(width: panelWidth, height: max(0, CGFloat(rows.count) * 66 + 4))
        emptyLabel.frame = CGRect(x: 0, y: 30, width: panelWidth, height: 24)
    }

    private func layoutAddCard() {
        addDash.frame = addCard.bounds
        let rect = addCard.bounds.insetBy(dx: 1, dy: 1)
        addDash.path = UIBezierPath(roundedRect: rect, cornerRadius: 13).cgPath

        addCircle.frame = CGRect(x: 12, y: (addCard.bounds.height - 36) / 2, width: 36, height: 36)
        addPlus.frame = CGRect(x: addCircle.frame.midX - 8, y: addCircle.frame.midY - 8, width: 16, height: 16)
        let textX: CGFloat = 58
        let textWidth = max(0, addCard.bounds.width - textX - 10)
        addTitle.frame = CGRect(x: textX, y: 15, width: textWidth, height: 20)
        addSub.frame = CGRect(x: textX, y: 36, width: textWidth, height: 30)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        refreshDynamicColors()
    }

    @objc private func dimTapped() { onClose?() }
    @objc private func closeTapped() { onClose?() }
    @objc private func reloadTapped() { onReload?() }
    @objc private func addTapped() { onAdd?() }
    @objc private func searchChanged() { rebuildRows() }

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
