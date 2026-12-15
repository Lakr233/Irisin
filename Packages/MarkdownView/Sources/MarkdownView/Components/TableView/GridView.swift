/// Fixed frame of a table: rounded border, title bar, header/stripe backgrounds, and row/column dividers.
final class GridView: UIView {
    private var widths: [CGFloat] = [], heights: [CGFloat] = []
    private(set) var scrollOffset: CGFloat = 0
    var columnsOrigin: CGFloat = 0 {
        didSet {
            if oldValue != columnsOrigin {
                setNeedsLayout()
            }
        }
    }

    var titleHeight: CGFloat = 0 {
        didSet {
            if oldValue != titleHeight {
                setNeedsLayout()
            }
        }
    }

    var padding: CGFloat = 2

    private let backgroundLayer = CAShapeLayer(), stripeLayer = CAShapeLayer(), headerBackgroundLayer = CAShapeLayer()
    private let shapeLayer = CAShapeLayer(), columnLineLayer = CAShapeLayer()
    private var theme: MarkdownTheme = .default
    private var hasHeaderRow = false

    /// Exact sublayer order: background, stripes, header, border/rows, columns.
    private var allLayers: [CAShapeLayer] {
        [backgroundLayer, stripeLayer, headerBackgroundLayer, shapeLayer, columnLineLayer]
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        backgroundLayer.strokeColor = UIColor.clear.cgColor
        backgroundLayer.lineWidth = 0
        stripeLayer.lineWidth = 0
        headerBackgroundLayer.lineWidth = 0
        shapeLayer.fillColor = UIColor.clear.cgColor
        columnLineLayer.fillColor = UIColor.clear.cgColor
        allLayers.forEach { layer.addSublayer($0) }
        updateThemeColors()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        updateThemeColors()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutLayers()
    }

    private func resolvedCGColor(_ color: UIColor) -> CGColor {
        color.resolvedColor(with: traitCollection).cgColor
    }

    private func updateThemeColors() {
        backgroundLayer.fillColor = resolvedCGColor(theme.table.cellBackgroundColor)
        stripeLayer.fillColor = resolvedCGColor(theme.table.stripeCellBackgroundColor)
        headerBackgroundLayer.fillColor = resolvedCGColor(theme.table.headerBackgroundColor)
        let border = resolvedCGColor(theme.table.borderColor)
        for lineLayer in [shapeLayer, columnLineLayer] {
            lineLayer.strokeColor = border
            lineLayer.lineWidth = theme.table.borderWidth
        }
    }

    private var totalWidth: CGFloat {
        max(0, bounds.width - padding * 2)
    }

    private var totalHeight: CGFloat {
        titleHeight + heights.reduce(0, +)
    }

    private var rowsTop: CGFloat {
        padding + titleHeight
    }

    var columnLinePositions: [CGFloat] {
        var x = columnsOrigin - scrollOffset
        return widths.dropLast().map { x += $0; return x }
    }

    private static func roundedRectPath(_ rect: CGRect, cornerRadius: CGFloat) -> CGPath {
        guard rect.width > 0, rect.height > 0 else { return CGMutablePath() }
        let r = min(max(0, cornerRadius), rect.width / 2, rect.height / 2)
        return UIBezierPath(roundedRect: rect, cornerRadius: r).cgPath
    }

    private func layoutLayers() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        allLayers.forEach { $0.frame = bounds }
        let lineWidth = theme.table.borderWidth, half = lineWidth / 2
        let inner = Self.roundedRectPath(
            CGRect(x: padding + lineWidth, y: padding + lineWidth, width: totalWidth - lineWidth * 2, height: totalHeight - lineWidth * 2),
            cornerRadius: theme.table.cornerRadius - lineWidth
        )
        backgroundLayer.path = inner
        for clipped in [stripeLayer, headerBackgroundLayer, columnLineLayer] {
            let mask = (clipped.mask as? CAShapeLayer) ?? CAShapeLayer()
            mask.path = inner
            clipped.mask = mask
        }

        let stripes = CGMutablePath(), startRow = hasHeaderRow ? 1 : 0
        var stripeY = rowsTop + heights.prefix(startRow).reduce(0, +)
        for index in startRow ..< heights.count {
            if (index - startRow) % 2 == 1 {
                stripes.addRect(CGRect(x: padding, y: stripeY, width: totalWidth, height: heights[index]))
            }
            stripeY += heights[index]
        }
        stripeLayer.path = stripes

        let header = CGMutablePath()
        if titleHeight > 0 {
            header.addRect(CGRect(x: padding, y: padding, width: totalWidth, height: titleHeight))
        }
        if hasHeaderRow, let headerHeight = heights.first {
            header.addRect(CGRect(x: padding, y: rowsTop, width: totalWidth, height: headerHeight))
        }
        headerBackgroundLayer.path = header

        let grid = CGMutablePath()
        grid.addPath(Self.roundedRectPath(
            CGRect(x: padding + half, y: padding + half, width: totalWidth - lineWidth, height: totalHeight - lineWidth),
            cornerRadius: theme.table.cornerRadius
        ))
        var rowY = rowsTop
        let boundaries = (titleHeight > 0 && !heights.isEmpty ? [rowY] : []) + heights.dropLast().map { rowY += $0; return rowY }
        for y in boundaries {
            grid.move(to: CGPoint(x: padding + half, y: y))
            grid.addLine(to: CGPoint(x: padding + totalWidth - half, y: y))
        }
        shapeLayer.path = grid
        updateColumnLines()
    }

    private func updateColumnLines() {
        let path = CGMutablePath(), bottom = padding + totalHeight
        for x in columnLinePositions where x > padding && x < padding + totalWidth {
            path.move(to: CGPoint(x: x, y: rowsTop))
            path.addLine(to: CGPoint(x: x, y: bottom))
        }
        columnLineLayer.path = path
    }

    func update(widths: [CGFloat], heights: [CGFloat]) {
        self.widths = widths
        self.heights = heights
        setNeedsLayout()
    }

    func setTheme(_ theme: MarkdownTheme) {
        self.theme = theme
        updateThemeColors()
        setNeedsLayout()
    }

    func setHeaderRow(_ hasHeader: Bool) {
        hasHeaderRow = hasHeader
        setNeedsLayout()
    }

    func setScrollOffset(_ offset: CGFloat) {
        guard scrollOffset != offset else { return }
        scrollOffset = offset
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        updateColumnLines()
        CATransaction.commit()
    }
}
