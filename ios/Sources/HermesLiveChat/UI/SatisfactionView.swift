import UIKit

/// Trim only to detect blanks: a configured label belongs to the plan, not the SDK.
struct SatisfactionDisplay {
    let config: SatisfactionFormConfig?
    let strings: ChatStrings

    private func configured(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    var modalTitle: String { configured(config?.modalTitle) ?? strings.modalTitle }
    var submitTitle: String { configured(config?.submitButtonText) ?? strings.submit }
    var thanks: String { configured(config?.thankYouText) ?? strings.thanks }
    var solvedPrompt: String { configured(config?.solvedItem?.prompt) ?? strings.solvedPrompt }

    func solvedLabel(_ solved: Bool) -> String {
        let item = config?.solvedItem
        return solved ? configured(item?.solvedLabel) ?? strings.solved : configured(item?.unsolvedLabel) ?? strings.notSolved
    }

    func ratingLabel(_ rating: Int?, resultLabel: String? = nil) -> String {
        guard let rating else { return strings.tapToRate }
        return configured(resultLabel) ?? configured(config?.ratingItem?.labels[String(rating)])
            ?? String(rating) + (rating == 1 ? strings.starSuffix : strings.starsSuffix)
    }

    func remarkPrompt(required: Bool) -> String {
        let prompt = configured(config?.remarkItem?.placeholder) ?? strings.remarkPlaceholder
        return prompt + (required ? strings.requiredSuffix : "")
    }
}

final class SatisfactionCardView: UIView {
    var onOpen: (() -> Void)?
    private let title = UILabel()
    private let detail = UILabel()
    private let button = UIButton(type: .system)

    private let strings: ChatStrings

    init(value: ConversationSatisfaction, strings: ChatStrings) {
        self.strings = strings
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
        isHidden = value.status == "not_invited"
        guard !isHidden else { return }
        if value.status == "evaluated" {
            let display = SatisfactionDisplay(config: value.formConfig, strings: strings)
            title.text = display.thanks
            var parts: [String] = []
            if let solved = value.solved { parts.append(display.solvedLabel(solved)) }
            if let rating = value.rating {
                let stars = String(repeating: "★", count: max(0, min(5, rating)))
                parts.append(stars + " " + display.ratingLabel(rating, resultLabel: value.ratingLabel))
            }
            if let remark = value.remark, !remark.isEmpty { parts.append("“\(remark)”") }
            detail.text = parts.joined(separator: " · "); button.isHidden = true
        } else if value.status == "expired" || ((value.status == "pending" || value.status == "skipped") && !value.isPendingAndValid) {
            title.text = strings.ratingExpired; detail.text = nil; button.isHidden = true
        } else {
            // 流内卡片标题按需求固定为“评价本次服务”，不复用弹窗标题。
            title.text = strings.rateService; detail.text = nil
            button.setTitle(strings.rateNow, for: .normal); button.isHidden = false
        }
        accessibilityLabel = title.text
    }

    @objc private func open() { onOpen?() }
}

final class SatisfactionSheetViewController: UIViewController, UITextViewDelegate {
    private let display: SatisfactionDisplay
    private var config: SatisfactionFormConfig? { display.config }
    private let remarkLimit = 500
    private let submit: (Bool?, Int?, String?) async throws -> ConversationSatisfaction
    private let skip: () async -> Void
    private let panel = UIView()
    private let scroll = UIScrollView()
    private let content = UIStackView()
    private let submitButton = UIButton(type: .system)
    private let ratingLabel = UILabel()
    private let placeholder = UILabel()
    private let countLabel = UILabel()
    private let errorLabel = UILabel()
    private let remark = UITextView()
    private var solvedTrueButton: UIButton?
    private var solvedFalseButton: UIButton?
    private var starButtons: [UIButton] = []
    private var selectedSolved: Bool?
    private var selectedRating: Int?
    private var lastScrollSize = CGSize.zero
    private var canSwipeToClose = false
    private var loading = false

    init(
        value: ConversationSatisfaction,
        strings: ChatStrings,
        submit: @escaping (Bool?, Int?, String?) async throws -> ConversationSatisfaction,
        skip: @escaping () async -> Void
    ) {
        display = SatisfactionDisplay(config: value.formConfig, strings: strings)
        self.submit = submit
        self.skip = skip
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.42)
        let tap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped(_:)))
        tap.cancelsTouchesInView = false
        view.addGestureRecognizer(tap)

        panel.backgroundColor = Palette.surface
        panel.layer.cornerRadius = 14
        panel.clipsToBounds = true
        panel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel)
        scroll.delegate = self
        scroll.keyboardDismissMode = .interactive
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(scroll)

        buildForm()
        let stack = UIStackView(arrangedSubviews: [makeHeader(), separator(), content])
        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        // 短表单按内容收高；键盘或小屏限制高度时只缩小滚动窗口，不压缩表单。
        let fit = scroll.heightAnchor.constraint(equalTo: stack.heightAnchor)
        fit.priority = .defaultLow
        let safe = view.safeAreaLayoutGuide
        let guide = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            panel.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 10),
            panel.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -10),
            panel.topAnchor.constraint(greaterThanOrEqualTo: safe.topAnchor, constant: 10),
            panel.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -10),
            scroll.topAnchor.constraint(equalTo: panel.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            stack.topAnchor.constraint(equalTo: guide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            fit
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard scroll.bounds.size != lastScrollSize else { return }
        lastScrollSize = scroll.bounds.size
        if remark.isFirstResponder {
            let field = remark.convert(remark.bounds, to: scroll)
            let footer = field.union(submitButton.convert(submitButton.bounds, to: scroll))
            scroll.scrollRectToVisible(footer.height <= scroll.bounds.height ? footer : field, animated: false)
        }
    }

    private func makeHeader() -> UIStackView {
        let title = UILabel()
        title.text = display.modalTitle
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = Palette.textPrimary
        title.numberOfLines = 0
        title.accessibilityTraits = .header
        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14)), for: .normal)
        close.tintColor = Palette.textMuted
        close.accessibilityLabel = display.strings.close
        close.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        close.widthAnchor.constraint(equalToConstant: 44).isActive = true
        close.heightAnchor.constraint(equalToConstant: 44).isActive = true
        let header = UIStackView(arrangedSubviews: [title, close])
        header.alignment = .center
        header.isLayoutMarginsRelativeArrangement = true
        header.directionalLayoutMargins = .init(top: 1, leading: 16, bottom: 1, trailing: 0)
        return header
    }

    private func separator() -> UIView {
        let line = UIView()
        line.backgroundColor = Palette.botBubbleBorder
        line.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)).isActive = true
        return line
    }

    private func buildForm() {
        content.axis = .vertical
        content.spacing = 14
        content.isLayoutMarginsRelativeArrangement = true
        content.directionalLayoutMargins = .init(top: 14, leading: 16, bottom: 16, trailing: 16)
        if let item = config?.solvedItem, item.enabled {
            addSolvedChoices(item)
        }
        if let item = config?.ratingItem, item.enabled {
            if config?.solvedItem?.enabled == true {
                let line = separator()
                content.addArrangedSubview(line)
                content.setCustomSpacing(8, after: line)
            }
            addStars(item)
        }
        if config?.remarkItem?.enabled == true {
            addRemark()
        }

        errorLabel.font = .preferredFont(forTextStyle: .footnote)
        errorLabel.textColor = Palette.errorText
        errorLabel.numberOfLines = 0
        errorLabel.textAlignment = .center
        errorLabel.isHidden = true
        content.addArrangedSubview(errorLabel)

        var style = UIButton.Configuration.filled()
        style.title = display.submitTitle
        style.titleLineBreakMode = .byCharWrapping
        style.cornerStyle = .capsule
        style.baseBackgroundColor = Palette.primary
        style.baseForegroundColor = Palette.onPrimary
        style.background.backgroundInsets = .init(top: 2, leading: 0, bottom: 2, trailing: 0)
        submitButton.configuration = style
        submitButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        submitButton.addTarget(self, action: #selector(submitTapped), for: .touchUpInside)
        content.addArrangedSubview(submitButton)
    }

    // 外层占满正文宽度，内层按按钮内容居中，长文案可在可用宽度内换行。
    private func addCenteredRow(_ buttons: [UIButton], spacing: CGFloat, bottomSpacing: CGFloat) {
        let row = UIStackView(arrangedSubviews: buttons)
        row.distribution = .fillEqually
        row.spacing = spacing
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let group = UIStackView(arrangedSubviews: [row])
        group.axis = .vertical
        group.alignment = .center
        content.addArrangedSubview(group)
        content.setCustomSpacing(bottomSpacing, after: group)
    }

    private func addSolvedChoices(_ item: SatisfactionSolvedItem) {
        let prompt = UILabel()
        prompt.textColor = Palette.textPrimary
        prompt.font = .systemFont(ofSize: 14, weight: .medium)
        prompt.textAlignment = .center
        prompt.numberOfLines = 0
        let text = NSMutableAttributedString(string: item.required ? "* " : "", attributes: [.foregroundColor: Palette.errorText])
        text.append(NSAttributedString(string: display.solvedPrompt))
        prompt.attributedText = text
        content.addArrangedSubview(prompt)
        content.setCustomSpacing(6, after: prompt)

        let yes = optionButton(display.solvedLabel(true), solved: true)
        let no = optionButton(display.solvedLabel(false), solved: false)
        solvedTrueButton = yes
        solvedFalseButton = no
        addCenteredRow([yes, no], spacing: 12, bottomSpacing: 9)
        refreshSolvedSelection()
    }

    private func optionButton(_ title: String, solved: Bool) -> UIButton {
        var style = UIButton.Configuration.plain()
        style.buttonSize = .small
        style.title = title
        style.titleLineBreakMode = .byCharWrapping
        style.image = UIImage(systemName: solved ? "hand.thumbsup" : "hand.thumbsdown")
        style.imagePadding = 6
        style.cornerStyle = .capsule
        style.contentInsets = .init(top: 10, leading: 14, bottom: 10, trailing: 14)
        style.background.backgroundInsets = .init(top: 5, leading: 0, bottom: 5, trailing: 0)
        style.background.strokeWidth = 1
        let button = UIButton(configuration: style)
        button.tag = solved ? 1 : 0
        button.addTarget(self, action: #selector(solvedTapped(_:)), for: .touchUpInside)
        return button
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
            var style = button.configuration
            style?.baseForegroundColor = selected ? Palette.primary : Palette.textSecondary
            style?.background.backgroundColor = selected ? Palette.primary.withAlphaComponent(0.1) : .clear
            style?.background.strokeColor = selected ? Palette.primary : Palette.botBubbleBorder
            button.configuration = style
            button.accessibilityTraits = selected ? [.button, .selected] : .button
        }
    }

    private func addStars(_ item: SatisfactionRatingItem) {
        let star = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22))
        for index in 1...5 {
            let button = UIButton(type: .system)
            button.tag = index
            button.setImage(star, for: .normal)
            button.accessibilityLabel = display.ratingLabel(index)
            button.addTarget(self, action: #selector(ratingTapped(_:)), for: .touchUpInside)
            starButtons.append(button)
        }
        let width = starButtons[0].widthAnchor.constraint(equalToConstant: 38)
        width.priority = .defaultHigh
        width.isActive = true
        addCenteredRow(starButtons, spacing: 0, bottomSpacing: 0)
        ratingLabel.textColor = Palette.textSecondary
        ratingLabel.font = .systemFont(ofSize: 13)
        ratingLabel.numberOfLines = 0
        ratingLabel.textAlignment = .center
        content.addArrangedSubview(ratingLabel)
        if item.defaultSelect == "five_stars" { selectedRating = 5 }
        refreshRatingSelection()
    }

    @objc private func ratingTapped(_ sender: UIButton) {
        selectedRating = selectedRating == sender.tag ? nil : sender.tag
        refreshRatingSelection()
        updateRemarkPrompt()
    }

    private func refreshRatingSelection() {
        for button in starButtons {
            let filled = button.tag <= (selectedRating ?? 0)
            button.tintColor = filled ? Palette.statusConnecting : Palette.textMuted.withAlphaComponent(0.45)
            button.accessibilityTraits = selectedRating == button.tag ? [.button, .selected] : .button
        }
        ratingLabel.text = display.ratingLabel(selectedRating)
    }

    private func addRemark() {
        remark.delegate = self
        remark.backgroundColor = Palette.surface
        remark.textColor = Palette.textPrimary
        remark.tintColor = Palette.primary
        remark.layer.borderWidth = 1
        remark.layer.borderColor = Palette.botBubbleBorder.cgColor
        remark.layer.cornerRadius = 8
        remark.font = .systemFont(ofSize: 14)
        remark.textContainer.lineFragmentPadding = 0
        remark.textContainerInset = .init(top: 8, left: 10, bottom: 8, right: 10)
        content.addArrangedSubview(remark)
        content.setCustomSpacing(4, after: remark)

        placeholder.font = remark.font
        placeholder.textColor = Palette.textMuted
        placeholder.numberOfLines = 0
        placeholder.isAccessibilityElement = false
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        remark.addSubview(placeholder)
        let frame = remark.frameLayoutGuide
        let height = remark.heightAnchor.constraint(equalToConstant: 72)
        height.priority = .defaultLow
        NSLayoutConstraint.activate([
            height, remark.heightAnchor.constraint(greaterThanOrEqualToConstant: 72),
            placeholder.topAnchor.constraint(equalTo: frame.topAnchor, constant: 8),
            placeholder.leadingAnchor.constraint(equalTo: frame.leadingAnchor, constant: 10),
            placeholder.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -10),
            placeholder.bottomAnchor.constraint(lessThanOrEqualTo: frame.bottomAnchor, constant: -8)
        ])
        updateRemarkPrompt()

        countLabel.textAlignment = .right
        countLabel.textColor = Palette.textMuted
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.text = "0/\(remarkLimit)"
        content.addArrangedSubview(countLabel)
    }

    private var remarkRequired: Bool {
        guard let item = config?.remarkItem, item.enabled else { return false }
        return item.required || (item.requireOnLowRating && selectedRating.map { item.requiredRatingLevels.contains($0) } == true)
    }

    private func updateRemarkPrompt() {
        guard config?.remarkItem?.enabled == true else { return }
        placeholder.text = display.remarkPrompt(required: remarkRequired)
        remark.accessibilityLabel = placeholder.text
    }

    func textViewDidChange(_ textView: UITextView) {
        var count = textView.text.count
        if count > remarkLimit && textView.markedTextRange == nil {
            textView.text = String(textView.text.prefix(remarkLimit))
            count = remarkLimit
        }
        placeholder.isHidden = count > 0
        countLabel.text = "\(count)/\(remarkLimit)"
    }

    private func showError(_ message: String) {
        errorLabel.text = message
        errorLabel.isHidden = false
        view.layoutIfNeeded()
        let error = errorLabel.convert(errorLabel.bounds, to: scroll)
        scroll.scrollRectToVisible(error.union(submitButton.convert(submitButton.bounds, to: scroll)), animated: true)
    }

    @objc private func submitTapped() {
        guard !loading else { return }
        remark.resignFirstResponder()
        let text = remark.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let item = config?.solvedItem, item.enabled, item.required, selectedSolved == nil {
            return showError(display.strings.solvedRequired)
        }
        if let item = config?.ratingItem, item.enabled, item.required, selectedRating == nil {
            return showError(display.strings.ratingRequired)
        }
        if remarkRequired && text.isEmpty {
            return showError(config?.remarkItem?.required == true ? display.strings.remarkRequired : display.strings.ratingRemarkRequired)
        }
        loading = true
        submitButton.isEnabled = false
        submitButton.configuration?.title = display.strings.submitting
        errorLabel.isHidden = true
        Task { [selectedSolved, selectedRating] in
            do {
                _ = try await submit(selectedSolved, selectedRating, text.isEmpty ? nil : String(text.prefix(remarkLimit)))
                dismiss(animated: true)
            } catch {
                loading = false
                submitButton.isEnabled = true
                submitButton.configuration?.title = display.submitTitle
                let expired = (error as? HermesLiveChatException)?.error == .satisfactionExpired
                showError(expired ? display.strings.ratingExpired : display.strings.submitFailed)
            }
        }
    }

    @objc private func backgroundTapped(_ gesture: UITapGestureRecognizer) { guard !panel.frame.contains(gesture.location(in: view)) else { return }; closeTapped() }
    @objc private func closeTapped() { guard !loading else { return }; loading = true; Task { await skip(); await MainActor.run { self.dismiss(animated: true) } } }

    // 复用滚动手势，避免额外的面板 pan 抢走表单或输入框的滚动。
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        canSwipeToClose = scrollView === scroll && scrollView.contentOffset.y <= 0 && !remark.isFirstResponder
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if scrollView === scroll, canSwipeToClose, scrollView.panGestureRecognizer.translation(in: view).y > 100 {
            closeTapped()
        }
    }
}
