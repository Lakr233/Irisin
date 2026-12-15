import MarkdownParser

func fittedTableColumnWidths(_ naturalWidths: [CGFloat], to availableWidth: CGFloat, outerPadding: CGFloat) -> [CGFloat] {
    guard !naturalWidths.isEmpty, availableWidth.isFinite, availableWidth > 0 else { return naturalWidths }
    let minimum = max(0, availableWidth - outerPadding * 2)
    let extra = minimum - naturalWidths.reduce(0, +)
    guard extra > 0 else { return naturalWidths }
    let perColumn = extra / CGFloat(naturalWidths.count)
    var fitted = naturalWidths.map { $0 + perColumn }
    if let last = fitted.indices.last {
        fitted[last] += minimum - fitted.reduce(0, +)
    }
    return fitted
}

extension TextLabel.HighlightRegion {
    @MainActor
    func dispatchLink(to handler: ((LinkPayload, NSRange, CGPoint) -> Void)?, from label: TextLabelView, in targetView: UIView?, at location: CGPoint) {
        let point = targetView.map { label.convert(location, to: $0) } ?? location
        if let url = attributes[.link] as? URL {
            handler?(.url(url), stringRange, point)
        } else if let string = attributes[.link] as? String {
            handler?(.string(string), stringRange, point)
        }
    }
}

final class TableView: UIView {
    typealias Rows = [NSAttributedString]

    let tableViewPadding: CGFloat = 2
    let layoutMetrics = TableLayoutMetrics.compact

    lazy var scrollView = HorizontalScrollView()
    private lazy var gridView = GridView()
    lazy var titleLabel = TableTitleLabel()
    lazy var copyControl: TableTapControl = makeTitleControl(symbol: TableSymbol.copy, title: TableTitleText.copy) { [weak self] in self?.copyTable() }
    lazy var expandControl: TableTapControl = makeTitleControl(symbol: TableSymbol.expand, title: TableTitleText.expand) { [weak self] in self?.openFullTable() }

    private(set) var contents: [Rows] = []
    private(set) var columnAlignments: [RawTableColumnAlignment] = []
    let mode: TableViewMode
    private(set) var display = TableDisplay(contents: [], mode: .inline, sort: nil)
    private(set) var sort: TableSort?
    private(set) var theme: MarkdownTheme = .default
    private(set) var sortControls: [TableTapControl] = []
    private(set) var sourceRows: [RawTableRow]?

    private var cellManager = TableViewCellManager()
    private var columnViews: [UIView] = [], widths: [CGFloat] = [], heights: [CGFloat] = []
    private var renderedSource: RenderedSource?

    weak var textSelectionDelegate: TextLabelViewDelegate?
    var linkHandler: ((LinkPayload, NSRange, CGPoint) -> Void)?
    var expandHandler: ((TableView) -> Void)?
    var sortHandler: ((TableView) -> Void)?

    let selectionGroup = TextSelectionGroup()
    var cellPositions: [ObjectIdentifier: TableCellPosition] = [:]

    var lastRestyledCellCount: Int {
        cellManager.lastRestyledCellCount
    }

    var cellViews: [TextLabelView] {
        cellManager.cells
    }

    private var numberOfRows: Int {
        display.rows.count
    }

    private var numberOfColumns: Int {
        contents.first?.count ?? 0
    }

    private var columnsInset: CGFloat {
        tableViewPadding + theme.table.borderWidth
    }

    private var rowsHeight: CGFloat {
        heights.reduce(0, +)
    }

    var titleHeight: CGFloat {
        mode == .inline ? titleLabel.barHeight : 0
    }

    var intrinsicContentHeight: CGFloat {
        ceil(titleHeight + rowsHeight) + tableViewPadding * 2
    }

    var naturalContentWidth: CGFloat {
        widths.reduce(0, +) + columnsInset * 2
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.noIntrinsicMetric, height: intrinsicContentHeight)
    }

    init(frame: CGRect, mode: TableViewMode) {
        self.mode = mode
        super.init(frame: frame)
        configureSelectionGroup()
        addSubview(gridView)
        addSubview(scrollView)
        scrollView.delegate = self
        if mode == .inline {
            ([titleLabel, copyControl, expandControl] as [UIView]).forEach { addSubview($0) }
        }
    }

    override convenience init(frame: CGRect) {
        self.init(frame: frame, mode: .inline)
    }

    convenience init(mode: TableViewMode) {
        self.init(frame: .zero, mode: mode)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setContents(_ contents: [Rows], columnAlignments: [RawTableColumnAlignment] = []) {
        guard !contentsEqual(self.contents, contents) || self.columnAlignments != columnAlignments else { return }
        self.contents = contents
        self.columnAlignments = columnAlignments
        configureCells()
        setNeedsLayout()
    }

    func setTheme(_ theme: MarkdownTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        gridView.setTheme(theme)
        cellManager.setTheme(theme)
        titleLabel.setTheme(theme)
        guard !contents.isEmpty else { return }
        configureCells()
        setNeedsLayout()
    }

    func applySort(_ sort: TableSort?) {
        guard mode == .sheet, self.sort != sort else { return }
        self.sort = sort
        guard !contents.isEmpty else { return }
        configureCells()
        setNeedsLayout()
        sortHandler?(self)
    }

    func openFullTable() {
        if let expandHandler {
            expandHandler(self)
        } else {
            TableSheetPresenter.present(self)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutContent()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        isUserInteractionEnabled && !isHidden && alpha > 0.01 && bounds.contains(point) ? interactionTarget(at: point, event: event) : nil
    }

    func interactionTarget(at point: CGPoint, event: UIEvent? = nil) -> UIView? {
        if let control = control(at: point) {
            return control
        }
        for cell in cellManager.cells.reversed() {
            if let target = cell.hitTestChild(at: point, in: self, event: event, fallbackToSelf: false) {
                return target
            }
        }
        let scrollPoint = scrollView.convert(point, from: self)
        return scrollView.bounds.contains(scrollPoint) && scrollView.canScrollHorizontally ? scrollView : nil
    }

    private func control(at point: CGPoint) -> TableTapControl? {
        let candidates = (mode == .inline ? [copyControl, expandControl] : []) + sortControls
        return candidates.first { !$0.isHidden && $0.superview != nil && $0.bounds.contains($0.convert(point, from: self)) }
    }

    private func layoutContent() {
        let inset = columnsInset
        scrollView.frame = CGRect(x: inset, y: tableViewPadding + titleHeight, width: max(0, bounds.width - inset * 2), height: rowsHeight)
        let layoutWidths = fittedTableColumnWidths(widths, to: scrollView.frame.width, outerPadding: 0)
        scrollView.contentSize = CGSize(width: layoutWidths.reduce(0, +), height: rowsHeight)

        gridView.frame = bounds
        gridView.padding = tableViewPadding
        gridView.titleHeight = titleHeight
        gridView.columnsOrigin = inset
        gridView.update(widths: layoutWidths, heights: heights)
        gridView.setScrollOffset(scrollView.horizontalScrollOffset)

        layoutCells(using: layoutWidths)
        layoutControls(using: layoutWidths)
        layoutTitleBar()
    }

    private func configureColumnViews(count: Int) {
        while columnViews.count < count {
            let view = UIView()
            if let control = sortControls.first {
                scrollView.insertSubview(view, belowSubview: control)
            } else {
                scrollView.addSubview(view)
            }
            columnViews.append(view)
        }
        while columnViews.count > count {
            columnViews.removeLast().removeFromSuperview()
        }
    }

    private func layoutCells(using layoutWidths: [CGFloat]) {
        guard !cellManager.cellSizes.isEmpty, !cellManager.cells.isEmpty else { return }
        guard layoutWidths.count == numberOfColumns, columnViews.count == numberOfColumns else {
            assertionFailure("Table layout width count must match its column count.")
            return
        }
        var y: CGFloat = 0
        let rowOffsets = heights.map { h -> CGFloat in defer { y += h }; return y }
        var x: CGFloat = 0
        for col in 0 ..< numberOfColumns {
            let colW = layoutWidths[col], align = columnAlignments[safe: col] ?? .none
            let textW = max(0, colW - layoutMetrics.horizontalCellPadding * 2)
            let placements = (0 ..< numberOfRows).map { row -> (cell: TextLabelView, size: CGSize, acc: CGFloat) in
                let cell = cellManager.cells[row * numberOfColumns + col]
                let acc = row == 0 ? (display.headerAccessoryWidths[safe: col] ?? 0) : 0
                let size = cell.intrinsicContentSize
                return (cell, CGSize(width: min(ceil(size.width), max(0, textW - acc)), height: ceil(size.height)), acc)
            }
            let contentW = placements.map { $0.size.width + $0.acc }.max() ?? 0
            columnViews[col].applyFrame(CGRect(x: x + layoutMetrics.horizontalCellPadding + Self.offset(of: align, in: textW - contentW), y: 0, width: contentW, height: y))
            for (row, p) in placements.enumerated() {
                p.cell.applyFrame(CGRect(x: Self.offset(of: align, in: contentW - p.acc - p.size.width), y: rowOffsets[row] + max(0, (heights[row] - p.size.height) / 2), width: p.size.width, height: p.size.height))
            }
            x += colW
        }
    }

    private static func offset(of alignment: RawTableColumnAlignment, in space: CGFloat) -> CGFloat {
        switch alignment {
        case .center: space / 2
        case .right: space
        case .left, .none: 0
        }
    }

    private func configureCells() {
        display = TableDisplay(contents: contents, mode: mode, sort: sort)
        cellManager.setTheme(theme)
        cellManager.setDelegate(self)
        configureColumnViews(count: display.rows.first?.count ?? 0)
        cellManager.configureCells(for: display.rows, columnAlignments: columnAlignments, headerAccessoryWidths: display.headerAccessoryWidths, in: columnViews, metrics: layoutMetrics)
        updateSelectionGroup()
        widths = cellManager.widths
        heights = cellManager.heights
        gridView.padding = tableViewPadding
        gridView.update(widths: widths, heights: heights)
        gridView.setHeaderRow(numberOfRows > 0)
        titleLabel.setHiddenRowCount(display.rowLimit.hiddenRowCount)
        configureControls(in: scrollView)
    }

    private func configureControls(in container: UIView) {
        guard mode == .sheet else { return }
        while sortControls.count < numberOfColumns {
            let col = sortControls.count, control = TableTapControl()
            control.handler = { [weak self] in guard let self else { return }; applySort(TableSort.next(afterTapping: col, current: sort)) }
            container.addSubview(control)
            sortControls.append(control)
        }
        while sortControls.count > numberOfColumns {
            sortControls.removeLast().removeFromSuperview()
        }
        for (col, control) in sortControls.enumerated() {
            let dir = sort?.column == col ? sort?.direction : nil
            control.setSymbol(dir.map { $0 == .ascending ? TableSymbol.sortAscending : TableSymbol.sortDescending })
            control.setAccessibleTitle(display.rows.first?[safe: col]?.string)
        }
    }

    private func layoutControls(using layoutWidths: [CGFloat]) {
        guard mode == .sheet, let headerHeight = heights.first, layoutWidths.count == numberOfColumns else { return }
        var x: CGFloat = 0
        for (col, control) in sortControls.enumerated() {
            guard let width = layoutWidths[safe: col] else { continue }
            let frame = CGRect(x: x, y: 0, width: width, height: headerHeight)
            let slot = TableHeaderSlot(columnFrame: frame, horizontalPadding: layoutMetrics.horizontalCellPadding, accessoryWidth: TableHeaderAccessory.width)
            control.applyFrame(frame)
            control.glyphFrame = slot.glyphFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
            x += width
        }
    }

    private struct RenderedSource {
        let rows: [RawTableRow], columnAlignments: [RawTableColumnAlignment], theme: MarkdownTheme
        let localeIdentifier: String, representedText: NSAttributedString
    }

    func representedText(reusingRows rows: [RawTableRow], columnAlignments: [RawTableColumnAlignment], theme: MarkdownTheme, content: MarkdownContent) -> NSAttributedString? {
        guard let src = renderedSource, src.theme == theme,
              src.localeIdentifier == content.locale.identifier, src.columnAlignments == columnAlignments, src.rows == rows
        else { return nil }
        return src.representedText
    }

    func rememberRenderedSource(rows: [RawTableRow], columnAlignments: [RawTableColumnAlignment], theme: MarkdownTheme, content: MarkdownContent, representedText: NSAttributedString) {
        sourceRows = rows
        renderedSource = RenderedSource(
            rows: rows, columnAlignments: columnAlignments, theme: theme,
            localeIdentifier: content.locale.identifier, representedText: representedText
        )
    }

    func forgetRenderedSource() {
        renderedSource = nil
    }

    private func contentsEqual(_ lhs: [Rows], _ rhs: [Rows]) -> Bool {
        lhs.elementsEqual(rhs) { $0.elementsEqual($1) { $0 === $1 || $0.isEqual(to: $1) } }
    }
}

extension TableView: TextLabelViewDelegate {
    func textLabelView(_ label: TextLabelView, didChangeSelection selection: NSRange?) {
        textSelectionDelegate?.textLabelView(label, didChangeSelection: selection)
    }

    func textLabelView(_ label: TextLabelView, didDragSelectionAt location: CGPoint) {
        textSelectionDelegate?.textLabelView(label, didDragSelectionAt: location)
    }

    func textLabelView(_ label: TextLabelView, didTapHighlightRegion highlightRegion: TextLabel.HighlightRegion, at location: CGPoint) {
        highlightRegion.dispatchLink(to: linkHandler, from: label, in: superview, at: location)
    }
}

extension TableView: TextLabel.AttachmentRepresentable {
    func attributedStringRepresentation() -> NSAttributedString {
        let result = NSMutableAttributedString(), tab = NSAttributedString(string: "\t"), nl = NSAttributedString(string: "\n")
        for (i, row) in contents.enumerated() {
            for cell in row {
                result.append(cell)
                result.append(tab)
            }
            if i < contents.count - 1 {
                result.append(nl)
            }
        }
        return result
    }
}

extension TableView: UIScrollViewDelegate {
    func scrollViewDidScroll(_: UIScrollView) {
        gridView.setScrollOffset(scrollView.horizontalScrollOffset)
    }
}
