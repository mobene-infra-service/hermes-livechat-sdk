import UIKit

final class SatisfactionCardView: UIView {
    var onOpen: (() -> Void)?
    private let title = UILabel()
    private let detail = UILabel()
    private let button = UIButton(type: .system)

    init(value: ConversationSatisfaction) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = UIColor.secondarySystemBackground
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = UIColor.separator.cgColor
        title.font = .preferredFont(forTextStyle: .headline)
        title.numberOfLines = 0
        detail.font = .preferredFont(forTextStyle: .subheadline)
        detail.numberOfLines = 0
        detail.textColor = .secondaryLabel
        button.addTarget(self, action: #selector(open), for: .touchUpInside)
        let content = UIStackView(arrangedSubviews: [title, detail, button])
        content.axis = .vertical
        content.spacing = 8
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor, constant: 14), content.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            content.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14), content.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10)
        ])
        update(value)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ value: ConversationSatisfaction) {
        if value.status == "evaluated" {
            let thanks = value.formConfig?.thankYouText ?? ""
            title.text = thanks.isEmpty ? "Thank you for your feedback!" : thanks
            var parts: [String] = []
            if let solved = value.solved { parts.append(solved ? "Solved" : "Not solved") }
            if let rating = value.rating { parts.append(String(repeating: "★", count: max(0, min(5, rating)))) }
            if let remark = value.remark, !remark.isEmpty { parts.append("“\(remark)”") }
            detail.text = parts.joined(separator: " · "); button.isHidden = true
        } else if value.status == "expired" || ((value.status == "pending" || value.status == "skipped") && !value.isPendingAndValid) {
            title.text = "Rating expired"; detail.text = nil; button.isHidden = true
        } else if value.status == "not_invited" {
            isHidden = true
            return
        } else {
            // 流内卡片标题按需求固定为“评价本次服务”，不复用弹窗标题。
            title.text = "Rate this service"; detail.text = nil; button.setTitle("Rate now", for: .normal); button.isHidden = false
        }
        accessibilityLabel = title.text
    }

    @objc private func open() { onOpen?() }
}

final class SatisfactionSheetViewController: UIViewController, UITextViewDelegate {
    private let value: ConversationSatisfaction
    private let submit: (Bool?, Int?, String?) async throws -> ConversationSatisfaction
    private let skip: () async -> Void
    private let panel = UIView()
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let solvedPromptLabel = UILabel()
    private let ratingLabel = UILabel()
    private let remarkPromptLabel = UILabel()
    private let errorLabel = UILabel()
    private let remark = UITextView()
    private var solvedTrueButton: UIButton?
    private var solvedFalseButton: UIButton?
    private var starButtons: [UIButton] = []
    private var selectedSolved: Bool?
    private var selectedRating: Int?
    private var panelBottom: NSLayoutConstraint!
    private var keyboardObserver: NSObjectProtocol?
    private var loading = false

    init(value: ConversationSatisfaction, submit: @escaping (Bool?, Int?, String?) async throws -> ConversationSatisfaction, skip: @escaping () async -> Void) {
        self.value = value; self.submit = submit; self.skip = skip
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.42)
        let tap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped(_:))); tap.cancelsTouchesInView = false; view.addGestureRecognizer(tap)
        panel.backgroundColor = .systemBackground; panel.layer.cornerRadius = 22; panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        panel.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(panel)
        panelBottom = panel.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: view.leadingAnchor), panel.trailingAnchor.constraint(equalTo: view.trailingAnchor), panelBottom,
            // 长表单不能顶到安全区之外；超出时由内部 UIScrollView 滚动。
            panel.topAnchor.constraint(greaterThanOrEqualTo: view.topAnchor, constant: 60)
        ])
        content.axis = .vertical; content.spacing = 14; content.translatesAutoresizingMaskIntoConstraints = false
        scroll.translatesAutoresizingMaskIntoConstraints = false; scroll.alwaysBounceVertical = true; scroll.addSubview(content); panel.addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: panel.topAnchor, constant: 18),
            scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18),
            scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -18),
            scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor)
        ])
        buildForm()
        keyboardObserver = NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] n in self?.keyboardChanged(n) }
        let pan = UIPanGestureRecognizer(target: self, action: #selector(panned(_:))); panel.addGestureRecognizer(pan)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        // viewDidLoad 阶段安全区尚未生效，这里补齐底部 Home Indicator 的内边距。
        scroll.contentInset.bottom = view.safeAreaInsets.bottom
    }

    deinit { if let keyboardObserver { NotificationCenter.default.removeObserver(keyboardObserver) } }

    private func buildForm() {
        let config = value.formConfig ?? SatisfactionFormConfig()
        let title = UILabel(); title.text = config.modalTitle; title.font = .preferredFont(forTextStyle: .title2); title.numberOfLines = 0
        let close = UIButton(type: .system); close.setTitle("×", for: .normal); close.titleLabel?.font = .systemFont(ofSize: 28); close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside); close.widthAnchor.constraint(equalToConstant: 36).isActive = true
        let header = UIStackView(arrangedSubviews: [title, close]); header.axis = .horizontal; header.alignment = .top; header.spacing = 8; content.addArrangedSubview(header)
        if let item = config.solvedItem, item.enabled {
            solvedPromptLabel.text = (item.required ? "* " : "") + item.prompt; solvedPromptLabel.numberOfLines = 0; content.addArrangedSubview(solvedPromptLabel)
            let row = UIStackView(); row.spacing = 8; row.distribution = .fillEqually
            let yes = optionButton(item.solvedLabel, solved: true)
            let no = optionButton(item.unsolvedLabel, solved: false)
            solvedTrueButton = yes; solvedFalseButton = no
            row.addArrangedSubview(yes); row.addArrangedSubview(no); content.addArrangedSubview(row)
            refreshSolvedSelection()
        }
        if let item = config.ratingItem, item.enabled {
            let prompt = UILabel(); prompt.text = "Rating"; prompt.font = .preferredFont(forTextStyle: .headline); content.addArrangedSubview(prompt)
            let row = UIStackView(); row.distribution = .fillEqually
            for index in 1...5 {
                let b = UIButton(type: .system); b.tag = index; b.setTitle("☆", for: .normal); b.titleLabel?.font = .systemFont(ofSize: 28); b.addTarget(self, action: #selector(ratingTapped(_:)), for: .touchUpInside); row.addArrangedSubview(b); starButtons.append(b)
            }
            content.addArrangedSubview(row); ratingLabel.textColor = .secondaryLabel; content.addArrangedSubview(ratingLabel)
            if item.defaultSelect == "five_stars" { selectedRating = 5 }
            refreshRatingSelection()
        }
        if let item = config.remarkItem, item.enabled {
            remarkPromptLabel.textColor = .secondaryLabel; remarkPromptLabel.numberOfLines = 0; content.addArrangedSubview(remarkPromptLabel); updateRemarkPrompt()
            remark.delegate = self; remark.layer.borderWidth = 1; remark.layer.borderColor = UIColor.separator.cgColor; remark.layer.cornerRadius = 8; remark.font = .preferredFont(forTextStyle: .body); remark.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8); remark.heightAnchor.constraint(equalToConstant: 100).isActive = true; content.addArrangedSubview(remark)
        }
        errorLabel.textColor = .systemRed; errorLabel.numberOfLines = 0; content.addArrangedSubview(errorLabel)
        let button = UIButton(type: .system); button.setTitle(config.submitButtonText, for: .normal); button.titleLabel?.font = .preferredFont(forTextStyle: .headline); button.addTarget(self, action: #selector(submitTapped), for: .touchUpInside); content.addArrangedSubview(button)
    }

    private func optionButton(_ title: String, solved: Bool) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.tag = solved ? 1 : 0
        b.layer.cornerRadius = 8
        b.layer.borderWidth = 1
        b.layer.borderColor = UIColor.separator.cgColor
        b.addTarget(self, action: #selector(solvedTapped(_:)), for: .touchUpInside)
        return b
    }

    @objc private func solvedTapped(_ sender: UIButton) {
        let tapped = sender.tag == 1
        selectedSolved = selectedSolved == tapped ? nil : tapped
        refreshSolvedSelection()
    }

    private func refreshSolvedSelection() {
        for (button, value) in [(solvedTrueButton, true), (solvedFalseButton, false)] {
            guard let button else { continue }
            let selected = selectedSolved == value
            button.backgroundColor = selected ? UIColor.systemBlue.withAlphaComponent(0.12) : .clear
            button.layer.borderColor = selected ? UIColor.systemBlue.cgColor : UIColor.separator.cgColor
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }

    @objc private func ratingTapped(_ sender: UIButton) {
        selectedRating = selectedRating == sender.tag ? nil : sender.tag
        refreshRatingSelection()
        updateRemarkPrompt()
    }

    private func refreshRatingSelection() {
        for button in starButtons {
            let filled = button.tag <= (selectedRating ?? 0)
            button.setTitle(filled ? "★" : "☆", for: .normal)
            button.accessibilityTraits = selectedRating == button.tag ? [.button, .selected] : .button
        }
        ratingLabel.text = selectedRating.map { value.formConfig?.ratingItem?.labels[String($0)] ?? "\($0) stars" } ?? "Tap a star to rate"
    }

    private func updateRemarkPrompt() {
        guard let item = value.formConfig?.remarkItem, item.enabled else { return }
        let ratingRequired = !item.required && item.requireOnLowRating && selectedRating.map { item.requiredRatingLevels.contains($0) } == true
        remarkPromptLabel.text = item.placeholder + ((item.required || ratingRequired) ? " (required)" : "")
    }

    @objc private func submitTapped() {
        guard !loading else { return }
        let config = value.formConfig
        let text = remark.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if config?.solvedItem?.enabled == true && config?.solvedItem?.required == true && selectedSolved == nil { errorLabel.text = "Please select whether your issue was resolved"; return }
        if config?.ratingItem?.enabled == true && config?.ratingItem?.required == true && selectedRating == nil { errorLabel.text = "Please select a rating"; return }
        if config?.remarkItem?.enabled == true && config?.remarkItem?.required == true && text.isEmpty { errorLabel.text = "Please enter your feedback"; return }
        if let item = config?.remarkItem, item.enabled, !item.required, item.requireOnLowRating, let rating = selectedRating, item.requiredRatingLevels.contains(rating), text.isEmpty { errorLabel.text = "Please tell us why you chose this rating"; return }
        loading = true; errorLabel.text = nil
        Task { do { _ = try await submit(selectedSolved, selectedRating, text.isEmpty ? nil : String(text.prefix(500))); await MainActor.run { self.dismiss(animated: true) } } catch { await MainActor.run { self.loading = false; self.errorLabel.text = (error as? HermesLiveChatException)?.message ?? "Unable to submit rating" } } }
    }

    @objc private func backgroundTapped(_ gesture: UITapGestureRecognizer) { guard !panel.frame.contains(gesture.location(in: view)) else { return }; closeTapped() }
    @objc private func closeTapped() { guard !loading else { return }; loading = true; Task { await skip(); await MainActor.run { self.dismiss(animated: true) } } }
    @objc private func panned(_ gesture: UIPanGestureRecognizer) { let y = gesture.translation(in: view).y; if gesture.state == .ended && y > 100 { closeTapped() } }
    private func keyboardChanged(_ n: Notification) { guard let frame = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }; let overlap = max(0, view.bounds.maxY - view.convert(frame, from: nil).minY); panelBottom.constant = -overlap; UIView.animate(withDuration: 0.25) { self.view.layoutIfNeeded() } }
    func textViewDidChange(_ textView: UITextView) { if textView.text.count > 500 { textView.text = String(textView.text.prefix(500)) } }
}
