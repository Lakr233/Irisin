@MainActor
enum CodeViewConfiguration {
    nonisolated static let barPadding: CGFloat = 8, codePadding: CGFloat = 8
    nonisolated static let codeLineSpacing: CGFloat = 4, lineNumberPadding: CGFloat = 8

    static func lineCount(in content: String) -> Int {
        guard !content.isEmpty else { return 1 }
        var lines = 1, prevCR = false
        for scalar in content.unicodeScalars {
            let v = scalar.value
            if v == 0x0A {
                if !prevCR {
                    lines += 1
                }; prevCR = false
            } else if v == 0x0D {
                lines += 1; prevCR = true
            } else {
                if v == 0x0B || v == 0x0C || v == 0x85 || v == 0x2028 || v == 0x2029 {
                    lines += 1
                }; prevCR = false
            }
        }
        return lines
    }

    static func intrinsicHeight(lineCount: Int, theme: MarkdownTheme = .default) -> CGFloat {
        let lh = theme.fonts.code.lineHeight
        return ceil(lh + barPadding * 2 + lh * CGFloat(lineCount) + codePadding * 2 + codeLineSpacing * CGFloat(max(lineCount - 1, 0)))
    }

    /// A code block's text: the code font and colour, with the line spacing the height above counts on.
    static func attributedCode(_ content: String, theme: MarkdownTheme) -> NSAttributedString {
        NSAttributedString(
            string: content,
            attributes: [
                .font: theme.fonts.code,
                .paragraphStyle: RenderCaches.paragraphStyle(lineSpacing: codeLineSpacing),
                .foregroundColor: theme.colors.code,
            ]
        )
    }
}

final class CodeView: UIView {
    nonisolated static let copyFeedbackDuration: TimeInterval = 1.5

    private var needsTextRebuild = false, cachedLineCount = 1

    var theme: MarkdownTheme = .default {
        didSet {
            guard oldValue != theme else { return }
            languageLabel.font = theme.fonts.code
            applyBackgroundColors()
            textView.selectionBackgroundColor = theme.colors.selectionBackground
            if !content.isEmpty {
                updateLineNumberView()
            }
            if oldValue.fonts.code != theme.fonts.code || oldValue.colors.code != theme.colors.code {
                needsTextRebuild = true
            }
        }
    }

    var language = "" {
        didSet {
            let display = language.isEmpty ? "</>" : language
            if languageLabel.text != display {
                languageLabel.text = display
            }
            if oldValue != language {
                resetCopyFeedback(); setNeedsLayout()
            }
        }
    }

    var content = "" {
        didSet {
            if oldValue != content {
                resetCopyFeedback()
            }
            guard oldValue != content || needsTextRebuild else { return }
            needsTextRebuild = false
            cachedLineCount = CodeViewConfiguration.lineCount(in: content)
            textView.attributedText = CodeViewConfiguration.attributedCode(content, theme: theme)
            updateLineNumberView()
            setNeedsLayout()
        }
    }

    lazy var barView = UIView()
    lazy var scrollView = HorizontalScrollView()
    lazy var copyButton = UIButton()
    lazy var expandButton = UIButton()
    lazy var languageLabel = BarTextLabel()
    lazy var textView = TextLabelView()
    lazy var lineNumberView = LineNumberView()

    /// Trailing-to-leading order: Expand, then Copy.
    var barButtons: [UIButton] {
        [expandButton, copyButton]
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureSubviews()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureSubviews() {
        setCornerRadius(8)
        clipsToBounds = false
        barView.setCornerRadius(8, maskedCorners: [.layerMinXMinYCorner, .layerMaxXMinYCorner])
        addSubview(barView)
        barView.addSubview(languageLabel)

        configureBarButton(copyButton, symbol: TableSymbol.copy, title: TableTitleText.copy, action: #selector(handleCopy(_:)))
        configureBarButton(expandButton, symbol: TableSymbol.expand, title: TableTitleText.expand, action: #selector(handleExpand(_:)))

        textView.backgroundColor = .clear
        textView.preferredMaxLayoutWidth = .greatestFiniteMagnitude
        textView.isSelectable = true
        textView.selectionBackgroundColor = theme.colors.selectionBackground

        let pad = CodeViewConfiguration.codePadding
        scrollView.blankLeadingWidth = pad
        scrollView.blankTrailingWidth = pad
        addSubview(scrollView)
        scrollView.addSubview(textView)

        lineNumberView.backgroundColor = .clear
        insertSubview(lineNumberView, belowSubview: scrollView)
        updateLineNumberView()
        applyBackgroundColors()
    }

    private func configureBarButton(_ button: UIButton, symbol: String, title: String?, action: Selector) {
        button.setBarSymbol(symbol)
        button.tintColor = .label
        button.accessibilityLabel = title
        button.addTarget(self, action: action, for: .touchUpInside)
        barView.addSubview(button)
    }

    private func applyBackgroundColors() {
        backgroundColor = theme.colors.codeBlockBackground
        barView.backgroundColor = theme.colors.codeBlockBarBackground
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        performLayout()
        updateLineNumberView()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        isUserInteractionEnabled && !isHidden && alpha > 0.01 && bounds.contains(point) ? interactionTarget(at: point, event: event) : nil
    }

    func interactionTarget(at point: CGPoint, event: UIEvent? = nil) -> UIView? {
        for button in barButtons where !button.isHidden {
            if let target = button.hitTestChild(at: point, in: self, event: event, fallbackToSelf: true) {
                return target
            }
        }
        if let target = textView.hitTestChild(at: point, in: self, event: event) {
            return target
        }
        let scrollPoint = scrollView.convert(point, from: self)
        return scrollView.bounds.contains(scrollPoint) && scrollView.canScrollHorizontally ? scrollView : nil
    }

    override var intrinsicContentSize: CGSize {
        let labelSize = languageLabel.intrinsicContentSize, textSize = textView.intrinsicContentSize
        let barHeight = labelSize.height + CodeViewConfiguration.barPadding * 2
        return CGSize(
            width: max(labelSize.width + CodeViewConfiguration.barPadding * 2, lineNumberView.intrinsicContentSize.width + textSize.width + CodeViewConfiguration.codePadding * 2),
            height: max(barHeight + textSize.height + CodeViewConfiguration.codePadding * 2, CodeViewConfiguration.intrinsicHeight(lineCount: cachedLineCount, theme: theme))
        )
    }

    private func performLayout() {
        let labelSize = languageLabel.intrinsicContentSize
        let barHeight = max(languageLabel.lineHeight, labelSize.height) + CodeViewConfiguration.barPadding * 2
        barView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: barHeight)
        languageLabel.frame = CGRect(origin: CGPoint(x: CodeViewConfiguration.barPadding, y: CodeViewConfiguration.barPadding), size: labelSize)

        let buttonSize = CGSize(width: TableTitleBar.buttonWidth, height: 44)
        var trailing = barView.bounds.width - 4
        for button in barButtons where !button.isHidden {
            trailing -= buttonSize.width
            button.applyFrame(CGRect(x: trailing, y: (barView.bounds.height - buttonSize.height) / 2, width: buttonSize.width, height: buttonSize.height))
        }

        let gutterWidth = lineNumberView.intrinsicContentSize.width
        lineNumberView.frame = CGRect(x: 0, y: barHeight, width: gutterWidth, height: bounds.height - barHeight)
        scrollView.frame = CGRect(x: gutterWidth, y: barHeight, width: bounds.width - gutterWidth, height: bounds.height - barHeight)

        let textSize = textView.intrinsicContentSize, pad = CodeViewConfiguration.codePadding
        textView.frame = CGRect(x: pad, y: pad, width: max(scrollView.bounds.width - pad * 2, textSize.width), height: textSize.height)
        scrollView.contentSize = CGSize(width: textView.frame.width + pad * 2, height: 0)
    }

    func updateLineNumberView() {
        lineNumberView.configure(
            lineCount: cachedLineCount, contentHeight: textView.intrinsicContentSize.height,
            lineSpacing: CodeViewConfiguration.codeLineSpacing, font: theme.fonts.code, textColor: theme.colors.body.withAlphaComponent(0.5)
        )
    }

    func showCopyFeedback() {
        copyButton.setBarSymbol(TableSymbol.copied)
        schedule(#selector(resetCopyFeedback), after: Self.copyFeedbackDuration)
    }

    @objc func resetCopyFeedback() {
        cancelScheduled(#selector(resetCopyFeedback))
        copyButton.setBarSymbol(TableSymbol.copy)
    }

    @objc func handleCopy(_: Any?) {
        FileExporter.copy(content, notify: true)
        showCopyFeedback()
    }

    @objc func handleExpand(_: Any?) {
        CodeSheetPresenter.present(self)
    }
}

extension CodeView: TextLabel.AttachmentRepresentable {
    func attributedStringRepresentation() -> NSAttributedString {
        textView.attributedText
    }
}

private extension UIButton {
    func setBarSymbol(_ name: String) {
        setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(scale: .small)), for: .normal)
    }
}
