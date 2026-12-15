final class LineNumberView: UIView {
    private struct Config: Equatable {
        var lineCount = 1, contentHeight: CGFloat = 0, lineSpacing: CGFloat = 0
        var font: UIFont = .monospacedSystemFont(ofSize: 12, weight: .regular)
        var textColor: UIColor = .secondaryLabel
        var verticalPadding: CGFloat = CodeViewConfiguration.codePadding
        var horizontalPadding: CGFloat = CodeViewConfiguration.lineNumberPadding
    }

    private var config = Config()
    private var cachedIntrinsicSize: CGSize?
    var lineCount: Int {
        config.lineCount
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(
        lineCount: Int, contentHeight: CGFloat, lineSpacing: CGFloat, font: UIFont, textColor: UIColor,
        verticalPadding: CGFloat = CodeViewConfiguration.codePadding, horizontalPadding: CGFloat = CodeViewConfiguration.lineNumberPadding
    ) {
        let next = Config(
            lineCount: lineCount, contentHeight: contentHeight, lineSpacing: lineSpacing, font: font,
            textColor: textColor, verticalPadding: verticalPadding, horizontalPadding: horizontalPadding
        )
        guard next != config else { return }
        let sizeChanged = config.lineCount != next.lineCount || config.contentHeight != next.contentHeight
            || config.font != next.font || config.verticalPadding != next.verticalPadding || config.horizontalPadding != next.horizontalPadding
        config = next
        setNeedsDisplay()
        if sizeChanged {
            cachedIntrinsicSize = nil
            invalidateIntrinsicContentSize()
        }
    }

    override var intrinsicContentSize: CGSize {
        if let cachedIntrinsicSize {
            return cachedIntrinsicSize
        }
        let textSize = "\(max(config.lineCount, 1))".size(withAttributes: [.font: config.font])
        let size = CGSize(width: textSize.width + config.horizontalPadding * 2, height: max(config.contentHeight, textSize.height) + config.verticalPadding * 2)
        cachedIntrinsicSize = size
        return size
    }

    private var linePitch: CGFloat {
        config.lineCount > 0 ? (config.contentHeight + config.lineSpacing) / CGFloat(config.lineCount) : 0
    }

    func lineMidY(_ lineNumber: Int) -> CGFloat {
        config.verticalPadding + CGFloat(lineNumber - 1) * linePitch + (linePitch - config.lineSpacing) / 2
    }

    /// Never clears the CGContext so snapshot/PDF/print contexts keep the code background beneath the gutter.
    override func draw(_ rect: CGRect) {
        let pitch = linePitch
        guard config.lineCount > 0, config.contentHeight > 0, pitch > 0 else { return }
        let first = max(1, Int(floor((rect.minY - config.verticalPadding) / pitch)))
        let last = min(config.lineCount, Int(ceil((rect.maxY - config.verticalPadding) / pitch)) + 1)
        guard first <= last else { return }

        let attributes: [NSAttributedString.Key: Any] = [.font: config.font, .foregroundColor: config.textColor]
        let textHeight = "0".size(withAttributes: attributes).height
        var digitCount = 0, textWidth: CGFloat = 0
        for lineNumber in first ... last {
            let str = "\(lineNumber)"
            if str.count != digitCount {
                digitCount = str.count
                textWidth = str.size(withAttributes: attributes).width
            }
            let rect = CGRect(x: bounds.width - config.horizontalPadding - textWidth, y: lineMidY(lineNumber) - textHeight / 2, width: textWidth, height: textHeight)
            str.draw(in: rect, withAttributes: attributes)
        }
    }
}
