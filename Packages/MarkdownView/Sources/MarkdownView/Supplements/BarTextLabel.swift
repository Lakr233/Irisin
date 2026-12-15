/// Single-line, non-interactive bar caption that tail-truncates with an ellipsis.
class BarTextLabel: TextLabelView {
    var text: String = "" {
        didSet {
            if oldValue != text {
                textDidChange()
            }
        }
    }

    var font: UIFont = .systemFont(ofSize: UIFont.systemFontSize) {
        didSet {
            if oldValue != font {
                textDidChange()
            }
        }
    }

    var textColor: UIColor = .label {
        didSet {
            if oldValue != textColor {
                textDidChange()
            }
        }
    }

    private var fittedWidth: CGFloat = -1
    private var textWidth: CGFloat?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isSelectable = false
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var lineHeight: CGFloat {
        ceil(font.ascender + abs(font.descender) + font.leading)
    }

    override var intrinsicContentSize: CGSize {
        let width = textWidth ?? ceil(width(of: text))
        textWidth = width
        return CGSize(width: width, height: lineHeight)
    }

    override func layoutSubviews() {
        fitTextIfNeeded()
        super.layoutSubviews()
    }

    private func textDidChange() {
        fittedWidth = -1
        textWidth = nil
        invalidateIntrinsicContentSize()
        fitTextIfNeeded()
    }

    private var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: textColor]
    }

    private func fitTextIfNeeded() {
        let width = bounds.width
        guard width != fittedWidth else { return }
        fittedWidth = width
        let fitted = NSAttributedString(string: Self.truncated(text, toFit: width, measure: self.width(of:)), attributes: attributes)
        if !attributedText.isEqual(to: fitted) {
            attributedText = fitted
        }
    }

    private func width(of string: String) -> CGFloat {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    static func truncated(_ text: String, toFit width: CGFloat, measure: (String) -> CGFloat) -> String {
        guard width > 0, measure(text) > width else { return text }
        let chars = Array(text)
        var low = 0, high = chars.count
        while low < high {
            let mid = (low + high + 1) / 2
            if measure(String(chars[..<mid]) + "…") <= width {
                low = mid
            } else {
                high = mid - 1
            }
        }
        let head = String(chars[..<low]).trimmingCharacters(in: .whitespaces)
        return head.isEmpty ? "…" : head + "…"
    }
}
