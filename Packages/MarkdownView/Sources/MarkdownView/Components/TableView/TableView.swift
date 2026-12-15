//
//  Created by ktiays on 2025/1/27.
//  Copyright (c) 2025 ktiays. All rights reserved.
//

import Litext
import MarkdownParser

/// `naturalWidths` stretched evenly to fill `availableWidth` less
/// `outerPadding` on each side, or as they are when they already fill it.
func fittedTableColumnWidths(
    _ naturalWidths: [CGFloat],
    to availableWidth: CGFloat,
    outerPadding: CGFloat
) -> [CGFloat] {
    guard !naturalWidths.isEmpty, availableWidth.isFinite, availableWidth > 0 else {
        return naturalWidths
    }

    let naturalWidth = naturalWidths.reduce(0, +)
    let minimumColumnsWidth = max(0, availableWidth - outerPadding * 2)
    let extraWidth = minimumColumnsWidth - naturalWidth
    guard extraWidth > 0 else { return naturalWidths }

    let extraWidthPerColumn = extraWidth / CGFloat(naturalWidths.count)
    var fittedWidths = naturalWidths.map { $0 + extraWidthPerColumn }
    if let lastIndex = fittedWidths.indices.last {
        fittedWidths[lastIndex] += minimumColumnsWidth - fittedWidths.reduce(0, +)
    }
    return fittedWidths
}

final class TableView: UIView {
    typealias Rows = [NSAttributedString]

    // MARK: - Constants

    let tableViewPadding: CGFloat = 2
    let layoutMetrics = TableLayoutMetrics.compact

    // MARK: - UI Components

    private lazy var scrollView: HorizontalClippingScrollView = .init()

    /// The border, title bar, row backgrounds and lines, which stay put
    /// while the columns scroll beneath them.
    private lazy var gridView: GridView = .init()

    /// The bar above the rows naming the table, with its buttons.
    lazy var titleLabel: TableTitleLabel = .init()
    lazy var copyControl: TableTapControl = makeTitleControl(
        symbol: TableSymbol.copy,
        title: TableTitleText.copy
    ) { [weak self] in self?.copyTable() }
    lazy var expandControl: TableTapControl = makeTitleControl(
        symbol: TableSymbol.expand,
        title: TableTitleText.expand
    ) { [weak self] in self?.openFullTable() }

    // MARK: - Properties

    /// Every row, header first, as given: what copying the table yields
    /// and what the full-table sheet shows.
    private(set) var contents: [Rows] = []
    private(set) var columnAlignments: [RawTableColumnAlignment] = []
    /// The rows drawn inline, capped by `TableRowLimit`.
    private(set) var visibleRows: [Rows] = []

    private var cellManager = TableViewCellManager()
    /// One view per column, holding that column's cells. A resize moves
    /// these rather than every cell: a cell keeps its place in its column's
    /// view however wide the column grows.
    private var columnViews: [UIView] = []
    private var widths: [CGFloat] = []
    private var heights: [CGFloat] = []
    private(set) var theme: MarkdownTheme = .default
    weak var textSelectionDelegate: TextLabelViewDelegate?
    var linkHandler: ((LinkPayload, NSRange, CGPoint) -> Void)?

    /// The parsed rows the cells were rendered from, which Copy writes back
    /// as Markdown. Nil for a table given only its rendered cells.
    var sourceRows: [RawTableRow]?

    /// The cells as one selection, row by row, so a drag can run from one
    /// cell into the next.
    let selectionGroup = TextSelectionGroup()
    /// Where each cell sits among the rows drawn.
    var cellPositions: [ObjectIdentifier: TableCellPosition] = [:]

    // MARK: - Computed Properties

    private var numberOfRows: Int {
        visibleRows.count
    }

    /// The cells drawn, row by row.
    var cellViews: [TextLabelView] {
        cellManager.cells
    }

    private var numberOfColumns: Int {
        contents.first?.count ?? 0
    }

    // MARK: - Initialization

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureSubviews()
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Setup

    private func configureSubviews() {
        configureSelectionGroup()
        addSubview(gridView)
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.backgroundColor = .clear
        scrollView.delegate = self
        addSubview(scrollView)
        for view in [titleLabel, copyControl, expandControl] as [UIView] {
            addSubview(view)
        }
    }

    /// How far the columns are scrolled from their start.
    private var scrollOffset: CGFloat {
        scrollView.contentOffset.x
    }

    /// Where the columns start: inside the border.
    private var columnsInset: CGFloat {
        tableViewPadding + theme.table.borderWidth
    }

    /// The title bar's height.
    var titleHeight: CGFloat {
        titleLabel.barHeight
    }

    private var rowsHeight: CGFloat {
        heights.reduce(0, +)
    }

    func setContents(
        _ contents: [Rows],
        columnAlignments: [RawTableColumnAlignment] = []
    ) {
        self.contents = contents
        self.columnAlignments = columnAlignments
        configureCells()
        setNeedsLayout()
    }

    func setTheme(_ theme: MarkdownTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        updateThemeAppearance()
        guard !contents.isEmpty else { return }
        configureCells()
        setNeedsLayout()
    }

    private func updateThemeAppearance() {
        gridView.setTheme(theme)
        cellManager.setTheme(theme)
        titleLabel.setTheme(theme)
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutContent()
    }

    private func layoutContent() {
        let inset = columnsInset
        scrollView.frame = CGRect(
            x: inset,
            y: tableViewPadding + titleHeight,
            width: max(0, bounds.width - inset * 2),
            height: rowsHeight
        )
        let layoutWidths = fittedTableColumnWidths(
            widths,
            to: scrollView.frame.width,
            outerPadding: 0
        )
        let contentSize = CGSize(width: layoutWidths.reduce(0, +), height: rowsHeight)
        scrollView.contentSize = contentSize

        gridView.frame = bounds
        gridView.padding = tableViewPadding
        gridView.titleHeight = titleHeight
        gridView.columnsOrigin = inset
        gridView.update(widths: layoutWidths, heights: heights)
        gridView.setScrollOffset(scrollOffset)

        layoutCells(using: layoutWidths)
        layoutTitleBar()
    }

    func interactionTarget(at point: CGPoint, event: UIEvent? = nil) -> UIView? {
        if let control = control(at: point) {
            return control
        }
        for cell in cellManager.cells.reversed() {
            let cellPoint = cell.convert(point, from: self)
            guard cell.bounds.contains(cellPoint) else { continue }
            if let target = cell.hitTest(cellPoint, with: event) {
                return target
            }
        }

        let scrollPoint = scrollView.convert(point, from: self)
        if scrollView.bounds.contains(scrollPoint),
           scrollView.contentSize.width > scrollView.bounds.width + 1
        {
            return scrollView
        }

        return nil
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled,
              !isHidden,
              alpha > 0.01,
              bounds.contains(point)
        else { return nil }

        return interactionTarget(at: point, event: event)
    }

    private func configureColumnViews(count: Int) {
        while columnViews.count < count {
            let view = UIView()
            scrollView.addSubview(view)
            columnViews.append(view)
        }
        while columnViews.count > count {
            columnViews.removeLast().removeFromSuperview()
        }
    }

    private func layoutCells(using layoutWidths: [CGFloat]) {
        guard !cellManager.cellSizes.isEmpty, !cellManager.cells.isEmpty else {
            return
        }
        guard layoutWidths.count == numberOfColumns, columnViews.count == numberOfColumns else {
            assertionFailure("Table layout width count must match its column count.")
            return
        }

        var rowOffsets: [CGFloat] = []
        var y: CGFloat = 0
        for height in heights {
            rowOffsets.append(y)
            y += height
        }

        var x: CGFloat = 0
        for column in 0 ..< numberOfColumns {
            let columnWidth = layoutWidths[column]
            let alignment = columnAlignments[safe: column] ?? .none
            let textWidth = max(0, columnWidth - layoutMetrics.horizontalCellPadding * 2)

            // A cell keeps the width its text was measured at rather than
            // the column's: a column stretched to fill the viewport then
            // never re-wraps a cell away from its row's height.
            let cells = (0 ..< numberOfRows).map { row in
                let cell = cellManager.cells[row * numberOfColumns + column]
                let size = cell.intrinsicContentSize
                let width = min(ceil(size.width), textWidth)
                return (cell: cell, size: CGSize(width: width, height: ceil(size.height)))
            }

            let contentWidth = cells.map(\.size.width).max() ?? 0
            columnViews[column].applyFrame(CGRect(
                x: x + layoutMetrics.horizontalCellPadding + Self.offset(of: alignment, in: textWidth - contentWidth),
                y: 0,
                width: contentWidth,
                height: y
            ))
            for (row, placement) in cells.enumerated() {
                let space = contentWidth - placement.size.width
                placement.cell.applyFrame(CGRect(
                    origin: CGPoint(
                        x: Self.offset(of: alignment, in: space),
                        y: rowOffsets[row] + max(0, (heights[row] - placement.size.height) / 2)
                    ),
                    size: placement.size
                ))
            }
            x += columnWidth
        }
    }

    /// Where content aligned to `alignment` starts in `space` left over.
    private static func offset(of alignment: RawTableColumnAlignment, in space: CGFloat) -> CGFloat {
        switch alignment {
        case .center: space / 2
        case .right: space
        case .left, .none: 0
        }
    }

    // MARK: - Content Size

    var intrinsicContentHeight: CGFloat {
        ceil(titleHeight + rowsHeight) + tableViewPadding * 2
    }

    override var intrinsicContentSize: CGSize {
        .init(
            width: Self.noIntrinsicMetric,
            height: intrinsicContentHeight
        )
    }

    // MARK: - Cell Configuration

    private func configureCells() {
        let rowLimit = TableRowLimit(rowCount: contents.count)
        visibleRows = rowLimit.visibleRows(of: contents)
        cellManager.setTheme(theme)
        cellManager.setDelegate(self)
        configureColumnViews(count: visibleRows.first?.count ?? 0)
        cellManager.configureCells(
            for: visibleRows,
            columnAlignments: columnAlignments,
            in: columnViews,
            metrics: layoutMetrics
        )
        updateSelectionGroup()

        widths = cellManager.widths
        heights = cellManager.heights

        gridView.padding = tableViewPadding
        gridView.update(widths: widths, heights: heights)

        gridView.setHeaderRow(numberOfRows > 0)
        titleLabel.setHiddenRowCount(rowLimit.hiddenRowCount)
    }
}

// MARK: - TextLabelViewDelegate

extension TableView: TextLabelViewDelegate {
    func textLabelView(_ label: TextLabelView, didChangeSelection selection: NSRange?) {
        textSelectionDelegate?.textLabelView(label, didChangeSelection: selection)
    }

    func textLabelView(_ label: TextLabelView, didDragSelectionAt location: CGPoint) {
        textSelectionDelegate?.textLabelView(label, didDragSelectionAt: location)
    }

    func textLabelView(_ label: TextLabelView, didTapHighlightRegion highlightRegion: TextLabel.HighlightRegion, at location: CGPoint) {
        let link = highlightRegion.attributes[NSAttributedString.Key.link]
        let range = highlightRegion.stringRange

        // Convert location from cell to MarkdownTextView coordinate system
        let locationInMarkdownView = superview.flatMap { label.convert(location, to: $0) } ?? location

        if let url = link as? URL {
            linkHandler?(.url(url), range, locationInMarkdownView)
        } else if let string = link as? String {
            linkHandler?(.string(string), range, locationInMarkdownView)
        }
    }
}

// MARK: - Scrolling

extension TableView: UIScrollViewDelegate {
    func scrollViewDidScroll(_: UIScrollView) {
        gridView.setScrollOffset(scrollOffset)
    }
}

// MARK: - Controls

extension TableView {
    /// The control under `point`, in the table's coordinates.
    private func control(at point: CGPoint) -> TableTapControl? {
        [copyControl, expandControl].first { control in
            guard !control.isHidden, control.superview != nil else { return false }
            return control.bounds.contains(control.convert(point, from: self))
        }
    }

    /// The theme the cells were last styled with.
    var currentTheme: MarkdownTheme {
        theme
    }

    /// Opens every row in a full-table sheet.
    func openFullTable() {
        TableSheetPresenter.present(self)
    }
}
