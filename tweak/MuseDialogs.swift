import UIKit

enum MuseDialogMetrics {
    static func width(for view: UIView) -> CGFloat {
        let width = view.bounds.width > 0 ? view.bounds.width : UIScreen.main.bounds.width
        return min(330, width * 0.88)
    }
}

struct MuseSheetAction {
    let title: String
    let subtitle: String?
    let symbol: String
    let destructive: Bool
    let handler: () -> Void
}

final class MuseDialogHostController: UIViewController {
    private let content: UIViewController

    init(content: UIViewController, transition: UIModalTransitionStyle) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = transition
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        addChild(content)
        content.view.frame = view.bounds
        content.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(content.view)
        content.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        content.view.frame = view.bounds
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        museLog("host appeared view=\(view.bounds) content=\(content.view.frame)")
        (content as? MuseOverlayAnimated)?.animateIn()
    }
}

final class MuseOverlay {
    static let shared = MuseOverlay()
    private weak var presenter: UIViewController?
    private weak var hostController: MuseDialogHostController?

    func present(
        _ controller: UIViewController,
        in preferredWindow: UIWindow?,
        animated: Bool = false,
        transition: UIModalTransitionStyle = .crossDissolve
    ) {
        guard hostController == nil else { return }
        guard let presenter = MuseDialog.topPresenter(in: preferredWindow) else {
            museLog("overlay no presenter")
            return
        }
        let host = MuseDialogHostController(content: controller, transition: transition)
        self.presenter = presenter
        self.hostController = host
        let window = presenter.view.window
        museLog("overlay present presenter=\(type(of: presenter)) level=\(window?.windowLevel.rawValue ?? -1) key=\(window?.isKeyWindow ?? false) bounds=\(window?.bounds ?? .zero) animated=\(animated) transition=\(transition.rawValue)")
        presenter.present(host, animated: animated) { [weak self] in
            museLog("overlay presented host=\(String(describing: self?.hostController))")
        }
    }

    func dismiss(animated: Bool = false, completion: (() -> Void)? = nil) {
        guard let host = hostController else {
            completion?()
            return
        }
        host.dismiss(animated: animated) { [weak self] in
            self?.hostController = nil
            self?.presenter = nil
            museLog("overlay dismiss animated=\(animated)")
            completion?()
        }
    }
}

enum MuseDialog {
    static func topPresenter(in window: UIWindow?) -> UIViewController? {
        guard let root = window?.rootViewController
            ?? UIApplication.shared.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? UIApplication.shared.windows.first?.rootViewController else { return nil }
        var current = root
        while let presented = current.presentedViewController, !presented.isBeingDismissed {
            current = presented
        }
        return current
    }

    static func host(from view: UIView) -> UIViewController? {
        var responder: UIResponder? = view
        while let current = responder {
            if let controller = current as? UIViewController {
                return controller
            }
            responder = current.next
        }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            if let root = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController {
                return root
            }
        }
        return nil
    }

    static func present(
        _ controller: UIViewController,
        from view: UIView,
        animated: Bool = false,
        transition: UIModalTransitionStyle = .crossDissolve,
        completion: (() -> Void)? = nil
    ) {
        MuseOverlay.shared.present(
            controller,
            in: view.window,
            animated: animated,
            transition: transition
        )
        completion?()
    }
}

protocol MuseOverlayAnimated: AnyObject {
    func animateIn()
}

final class MuseSheetViewController: UIViewController, MuseOverlayAnimated {
    private let dim = UIControl()
    private let panel = UIView()
    private let titleLabel = UILabel()
    private let stack = UIStackView()
    private let cancelButton = UIButton(type: .system)
    private let sheetTitle: String
    private let actions: [MuseSheetAction]
    private var didAnimateIn = false

    static func present(title: String, actions: [MuseSheetAction], from view: UIView) {
        MuseDialog.present(MuseSheetViewController(title: title, actions: actions), from: view)
    }

    init(title: String, actions: [MuseSheetAction]) {
        self.sheetTitle = title
        self.actions = actions
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.alpha = 0
        dim.translatesAutoresizingMaskIntoConstraints = false
        dim.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        view.addSubview(dim)

        panel.backgroundColor = MuseTheme.cardBackground
        panel.translatesAutoresizingMaskIntoConstraints = false
        panel.layer.cornerRadius = 24
        panel.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        panel.clipsToBounds = true
        view.addSubview(panel)

        let grab = UIView()
        grab.backgroundColor = MuseTheme.line
        grab.layer.cornerRadius = 2
        panel.addSubview(grab)
        grab.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = sheetTitle
        titleLabel.textColor = MuseTheme.textPrimary
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        panel.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        stack.axis = .vertical
        stack.spacing = 0
        panel.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.setTitle("取消", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        cancelButton.setTitleColor(MuseTheme.textMuted, for: .normal)
        cancelButton.backgroundColor = MuseTheme.sidebarFill
        cancelButton.layer.cornerRadius = 14
        cancelButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: cancelButton)
        panel.addSubview(cancelButton)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            dim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dim.topAnchor.constraint(equalTo: view.topAnchor),
            dim.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.widthAnchor.constraint(equalToConstant: MuseDialogMetrics.width(for: view)),
            panel.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            grab.topAnchor.constraint(equalTo: panel.topAnchor, constant: 8),
            grab.centerXAnchor.constraint(equalTo: panel.centerXAnchor),
            grab.widthAnchor.constraint(equalToConstant: 36),
            grab.heightAnchor.constraint(equalToConstant: 4),

            titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
            titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 24),

            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 12),

            cancelButton.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14),
            cancelButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
            cancelButton.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 12),
            cancelButton.heightAnchor.constraint(equalToConstant: 48),
            cancelButton.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -10),
        ])

        for (index, action) in actions.enumerated() {
            let row = makeRow(action)
            stack.addArrangedSubview(row)
            if index < actions.count - 1 {
                let line = UIView()
                line.backgroundColor = MuseTheme.line
                line.heightAnchor.constraint(equalToConstant: 1).isActive = true
                let wrap = UIView()
                wrap.addSubview(line)
                line.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    line.leadingAnchor.constraint(equalTo: wrap.leadingAnchor, constant: 56),
                    line.trailingAnchor.constraint(equalTo: wrap.trailingAnchor, constant: -12),
                    line.topAnchor.constraint(equalTo: wrap.topAnchor),
                    line.bottomAnchor.constraint(equalTo: wrap.bottomAnchor),
                ])
                stack.addArrangedSubview(wrap)
            }
        }

        panel.transform = CGAffineTransform(
            translationX: -MuseDialogMetrics.width(for: view) - 20,
            y: 0
        )
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        animateIn()
    }

    func animateIn() {
        guard !didAnimateIn else { return }
        didAnimateIn = true
        view.layoutIfNeeded()
        museLog("sheet animate view=\(view.bounds) panel=\(panel.frame) transform=\(panel.transform) dim=\(dim.alpha)")
        UIView.animate(withDuration: 0.26, delay: 0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.2) {
            self.panel.transform = .identity
            self.dim.alpha = 1
        } completion: { _ in
            museLog("sheet shown panel=\(self.panel.frame) alpha=\(self.dim.alpha) hidden=\(self.panel.isHidden)")
        }
    }

    private func makeRow(_ action: MuseSheetAction) -> UIControl {
        let row = UIControl()
        row.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let iconWrap = UIView()
        iconWrap.backgroundColor = (action.destructive ? MuseTheme.redPill : MuseTheme.bluePill)
        iconWrap.layer.cornerRadius = 15
        iconWrap.isUserInteractionEnabled = false
        row.addSubview(iconWrap)
        iconWrap.translatesAutoresizingMaskIntoConstraints = false

        let icon = UIImageView(image: UIImage(systemName: action.symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .semibold)))
        icon.tintColor = action.destructive ? MuseTheme.redText : MuseTheme.blueText
        icon.isUserInteractionEnabled = false
        iconWrap.addSubview(icon)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = action.title
        label.textColor = action.destructive ? MuseTheme.redText : MuseTheme.textPrimary
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.isUserInteractionEnabled = false
        row.addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            iconWrap.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 10),
            iconWrap.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            iconWrap.widthAnchor.constraint(equalToConstant: 30),
            iconWrap.heightAnchor.constraint(equalToConstant: 30),
            icon.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: iconWrap.trailingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            label.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])

        if let subtitle = action.subtitle, !subtitle.isEmpty {
            label.font = .systemFont(ofSize: 14.5, weight: .semibold)
            let sub = UILabel()
            sub.text = subtitle
            sub.textColor = MuseTheme.textMuted
            sub.font = .systemFont(ofSize: 11)
            sub.isUserInteractionEnabled = false
            row.addSubview(sub)
            sub.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                sub.leadingAnchor.constraint(equalTo: label.leadingAnchor),
                sub.topAnchor.constraint(equalTo: label.bottomAnchor, constant: 1),
            ])
        }

        row.addTarget(self, action: #selector(rowTapped(_:)), for: .touchUpInside)
        MusePressFeedback.attach(to: row, scale: 0.98)
        return row
    }

    @objc private func rowTapped(_ sender: UIControl) {
        museLog("sheet row tapped")
        let rows = stack.arrangedSubviews.compactMap { $0 as? UIControl }
        guard let index = rows.firstIndex(of: sender), index < actions.count else { return }
        let action = actions[index]
        UIView.animate(withDuration: 0.18, animations: {
            self.panel.transform = CGAffineTransform(
                translationX: -MuseDialogMetrics.width(for: self.view) - 20,
                y: 0
            )
            self.dim.alpha = 0
        }) { _ in
            MuseOverlay.shared.dismiss {
                action.handler()
            }
        }
    }

    @objc private func closeTapped() {
        museLog("sheet close tapped")
        UIView.animate(withDuration: 0.18, animations: {
            self.panel.transform = CGAffineTransform(
                translationX: -MuseDialogMetrics.width(for: self.view) - 20,
                y: 0
            )
            self.dim.alpha = 0
        }) { _ in
            MuseOverlay.shared.dismiss()
        }
    }
}

final class MuseConfirmViewController: UIViewController, MuseOverlayAnimated {
    private let dim = UIControl()
    private let card = UIView()
    private let iconWrap = UIView()
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let confirmButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let titleText: String
    private let messageText: String
    private let confirmTitle: String
    private let destructive: Bool
    private let singleButton: Bool
    private let symbolName: String?
    private let iconTint: UIColor?
    private let iconBackground: UIColor?
    private let cancelTitle: String
    private let confirmColor: UIColor?
    private let onConfirm: (() -> Void)?
    private let onCancel: (() -> Void)?
    private var didAnimateIn = false

    static func present(
        title: String,
        message: String,
        confirmTitle: String,
        destructive: Bool,
        singleButton: Bool = false,
        symbol: String? = nil,
        iconTint: UIColor? = nil,
        iconBackground: UIColor? = nil,
        cancelTitle: String = "取消",
        confirmColor: UIColor? = nil,
        from view: UIView,
        onConfirm: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil
    ) {
        let controller = MuseConfirmViewController(
            title: title, message: message, confirmTitle: confirmTitle,
            destructive: destructive, singleButton: singleButton,
            symbol: symbol, iconTint: iconTint, iconBackground: iconBackground,
            cancelTitle: cancelTitle, confirmColor: confirmColor,
            onConfirm: onConfirm, onCancel: onCancel
        )
        MuseDialog.present(controller, from: view)
    }

    init(
        title: String,
        message: String,
        confirmTitle: String,
        destructive: Bool,
        singleButton: Bool = false,
        symbol: String? = nil,
        iconTint: UIColor? = nil,
        iconBackground: UIColor? = nil,
        cancelTitle: String = "取消",
        confirmColor: UIColor? = nil,
        onConfirm: (() -> Void)?,
        onCancel: (() -> Void)? = nil
    ) {
        self.titleText = title
        self.messageText = message
        self.confirmTitle = confirmTitle
        self.destructive = destructive
        self.singleButton = singleButton
        self.symbolName = symbol
        self.iconTint = iconTint
        self.iconBackground = iconBackground
        self.cancelTitle = cancelTitle
        self.confirmColor = confirmColor
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        view.addSubview(dim)
        dim.translatesAutoresizingMaskIntoConstraints = false

        card.backgroundColor = MuseTheme.cardBackground
        card.layer.cornerRadius = 22
        card.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.18
        card.layer.shadowRadius = 18
        card.layer.shadowOffset = CGSize(width: 0, height: 8)
        view.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false

        iconWrap.backgroundColor = iconBackground ?? (destructive ? MuseTheme.redPill : MuseTheme.bluePill)
        iconWrap.layer.cornerRadius = 22
        card.addSubview(iconWrap)
        iconWrap.translatesAutoresizingMaskIntoConstraints = false

        let defaultSymbol = destructive ? "trash" : "exclamationmark"
        iconView.image = UIImage(systemName: symbolName ?? defaultSymbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
        iconView.tintColor = iconTint ?? (destructive ? MuseTheme.redText : MuseTheme.blueText)
        iconWrap.addSubview(iconView)
        iconView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = titleText
        titleLabel.textColor = MuseTheme.textPrimary
        titleLabel.font = .systemFont(ofSize: 17, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        card.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        messageLabel.text = messageText
        messageLabel.textColor = MuseTheme.textMuted
        messageLabel.font = .systemFont(ofSize: 12.5)
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        card.addSubview(messageLabel)
        messageLabel.translatesAutoresizingMaskIntoConstraints = false

        confirmButton.setTitle(confirmTitle, for: .normal)
        confirmButton.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .semibold)
        confirmButton.setTitleColor(.white, for: .normal)
        confirmButton.backgroundColor = confirmColor ?? (destructive ? MuseTheme.red : MuseTheme.blue)
        confirmButton.layer.cornerRadius = 13
        confirmButton.addTarget(self, action: #selector(confirmTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: confirmButton)
        card.addSubview(confirmButton)
        confirmButton.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.setTitle(cancelTitle, for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 14.5, weight: .semibold)
        cancelButton.setTitleColor(MuseTheme.textPrimary, for: .normal)
        cancelButton.backgroundColor = MuseTheme.sidebarFill
        cancelButton.layer.cornerRadius = 13
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: cancelButton)
        card.addSubview(cancelButton)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.isHidden = singleButton

        NSLayoutConstraint.activate([
            dim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dim.topAnchor.constraint(equalTo: view.topAnchor),
            dim.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: MuseDialogMetrics.width(for: view)),

            iconWrap.topAnchor.constraint(equalTo: card.topAnchor, constant: 22),
            iconWrap.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            iconWrap.widthAnchor.constraint(equalToConstant: 44),
            iconWrap.heightAnchor.constraint(equalToConstant: 44),
            iconView.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconWrap.centerYAnchor),

            titleLabel.topAnchor.constraint(equalTo: iconWrap.bottomAnchor, constant: 12),
            titleLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            messageLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),
            messageLabel.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            messageLabel.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),

            cancelButton.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            cancelButton.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            cancelButton.heightAnchor.constraint(equalToConstant: 44),
            confirmButton.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            confirmButton.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -16),
            confirmButton.heightAnchor.constraint(equalToConstant: 44),
            confirmButton.leadingAnchor.constraint(equalTo: singleButton ? card.leadingAnchor : cancelButton.trailingAnchor, constant: singleButton ? 16 : 10),
            cancelButton.widthAnchor.constraint(equalTo: confirmButton.widthAnchor),
            messageLabel.bottomAnchor.constraint(lessThanOrEqualTo: confirmButton.topAnchor, constant: -16),
        ])
        dim.alpha = 0
        card.transform = CGAffineTransform(
            translationX: -MuseDialogMetrics.width(for: view) - 20,
            y: 0
        )
    }

    func animateIn() {
        guard !didAnimateIn else { return }
        didAnimateIn = true
        view.layoutIfNeeded()
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.0) {
            self.card.transform = .identity
            self.dim.alpha = 1
        }
    }

    private func dismissAnimated(completion: (() -> Void)? = nil) {
        UIView.animate(withDuration: 0.20, animations: {
            self.card.transform = CGAffineTransform(
                translationX: -MuseDialogMetrics.width(for: self.view) - 20,
                y: 0
            )
            self.dim.alpha = 0
        }) { _ in
            MuseOverlay.shared.dismiss(completion: completion)
        }
    }

    @objc private func confirmTapped() {
        dismissAnimated {
            self.onConfirm?()
        }
    }

    @objc private func cancelTapped() {
        dismissAnimated {
            self.onCancel?()
        }
    }
}

final class MuseFormViewController: UIViewController, MuseOverlayAnimated {
    private let dim = UIControl()
    private let panel = UIView()
    private let titleLabel = UILabel()
    private let fieldsStack = UIStackView()
    private let saveButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)
    private let titleText: String
    private let fields: [(String, String)]
    private let onSave: ([String]) -> Void
    private var textFields: [UITextField] = []
    private var didAnimateIn = false

    static func present(title: String, fields: [(String, String)], from view: UIView, onSave: @escaping ([String]) -> Void) {
        MuseDialog.present(MuseFormViewController(title: title, fields: fields, onSave: onSave), from: view)
    }

    init(title: String, fields: [(String, String)], onSave: @escaping ([String]) -> Void) {
        self.titleText = title
        self.fields = fields
        self.onSave = onSave
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        dim.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        dim.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        view.addSubview(dim)
        dim.translatesAutoresizingMaskIntoConstraints = false

        panel.backgroundColor = MuseTheme.cardBackground
        panel.layer.cornerRadius = 24
        panel.layer.maskedCorners = [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        panel.clipsToBounds = true
        view.addSubview(panel)
        panel.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.text = titleText
        titleLabel.textColor = MuseTheme.textPrimary
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        panel.addSubview(titleLabel)
        titleLabel.translatesAutoresizingMaskIntoConstraints = false

        for (label, value) in fields {
            let item = UIView()
            let title = UILabel()
            title.text = label
            title.textColor = MuseTheme.textMuted
            title.font = .systemFont(ofSize: 11.5)
            item.addSubview(title)
            title.translatesAutoresizingMaskIntoConstraints = false

            let field = UITextField()
            field.text = value
            field.textColor = MuseTheme.textPrimary
            field.font = .systemFont(ofSize: 15)
            field.backgroundColor = MuseTheme.sidebarFill
            field.layer.cornerRadius = 12
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.setLeftPadding(12)
            item.addSubview(field)
            field.translatesAutoresizingMaskIntoConstraints = false
            textFields.append(field)

            NSLayoutConstraint.activate([
                title.leadingAnchor.constraint(equalTo: item.leadingAnchor),
                title.topAnchor.constraint(equalTo: item.topAnchor),
                title.heightAnchor.constraint(equalToConstant: 16),
                field.leadingAnchor.constraint(equalTo: item.leadingAnchor),
                field.trailingAnchor.constraint(equalTo: item.trailingAnchor),
                field.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5),
                field.heightAnchor.constraint(equalToConstant: 44),
                field.bottomAnchor.constraint(equalTo: item.bottomAnchor),
            ])
            fieldsStack.addArrangedSubview(item)
        }
        fieldsStack.axis = .vertical
        fieldsStack.spacing = 12
        panel.addSubview(fieldsStack)
        fieldsStack.translatesAutoresizingMaskIntoConstraints = false

        saveButton.setTitle("保存", for: .normal)
        saveButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        saveButton.setTitleColor(.white, for: .normal)
        saveButton.backgroundColor = MuseTheme.blue
        saveButton.layer.cornerRadius = 14
        saveButton.addTarget(self, action: #selector(saveTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: saveButton)
        panel.addSubview(saveButton)
        saveButton.translatesAutoresizingMaskIntoConstraints = false

        cancelButton.setTitle("取消", for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        cancelButton.setTitleColor(MuseTheme.textMuted, for: .normal)
        cancelButton.backgroundColor = MuseTheme.sidebarFill
        cancelButton.layer.cornerRadius = 14
        cancelButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        MusePressFeedback.attach(to: cancelButton)
        panel.addSubview(cancelButton)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillChange(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )

        NSLayoutConstraint.activate([
            dim.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            dim.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            dim.topAnchor.constraint(equalTo: view.topAnchor),
            dim.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.widthAnchor.constraint(equalToConstant: MuseDialogMetrics.width(for: view)),
            panel.centerYAnchor.constraint(equalTo: view.centerYAnchor),

            titleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
            titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 22),

            fieldsStack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18),
            fieldsStack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -18),
            fieldsStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 14),

            cancelButton.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
            cancelButton.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12),
            cancelButton.heightAnchor.constraint(equalToConstant: 46),
            saveButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
            saveButton.bottomAnchor.constraint(equalTo: cancelButton.bottomAnchor),
            saveButton.heightAnchor.constraint(equalToConstant: 46),
            saveButton.leadingAnchor.constraint(equalTo: cancelButton.trailingAnchor, constant: 10),
            cancelButton.widthAnchor.constraint(equalTo: saveButton.widthAnchor),
            fieldsStack.bottomAnchor.constraint(equalTo: saveButton.topAnchor, constant: -16),
        ])
        dim.alpha = 0
        panel.transform = CGAffineTransform(
            translationX: -MuseDialogMetrics.width(for: view) - 20,
            y: 0
        )
    }

    func animateIn() {
        guard !didAnimateIn else { return }
        didAnimateIn = true
        view.layoutIfNeeded()
        UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.0) {
            self.panel.transform = .identity
            self.dim.alpha = 1
        }
    }

    private func dismissAnimated(completion: (() -> Void)? = nil) {
        UIView.animate(withDuration: 0.20, animations: {
            self.panel.transform = CGAffineTransform(
                translationX: -MuseDialogMetrics.width(for: self.view) - 20,
                y: 0
            )
            self.dim.alpha = 0
        }) { _ in
            MuseOverlay.shared.dismiss(completion: completion)
        }
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let info = notification.userInfo,
              let frameValue = info[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
        let frame = view.convert(frameValue.cgRectValue, from: nil)
        let overlap = max(0, view.bounds.maxY - frame.minY)
        let offset = max(0, overlap - view.safeAreaInsets.bottom)
        let duration = (info[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        UIView.animate(withDuration: duration) {
            self.panel.transform = CGAffineTransform(translationX: 0, y: -offset)
        }
    }

    @objc private func saveTapped() {
        let values = textFields.map { $0.text ?? "" }
        dismissAnimated {
            self.onSave(values)
        }
    }

    @objc private func cancelTapped() {
        dismissAnimated()
    }
}

private extension UITextField {
    func setLeftPadding(_ width: CGFloat) {
        let spacer = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 1))
        leftView = spacer
        leftViewMode = .always
    }
}
