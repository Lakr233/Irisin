import MarkdownParser

struct TableLayoutMetrics: Equatable {
    let minimumColumnWidth: CGFloat, maximumColumnWidth: CGFloat
    let horizontalCellPadding: CGFloat, verticalCellPadding: CGFloat, minimumRowHeight: CGFloat

    static let compact = TableLayoutMetrics(minimumColumnWidth: 88, maximumColumnWidth: 280, horizontalCellPadding: 9, verticalCellPadding: 7, minimumRowHeight: 38)

    init(minimumColumnWidth: CGFloat, maximumColumnWidth: CGFloat, horizontalCellPadding: CGFloat, verticalCellPadding: CGFloat, minimumRowHeight: CGFloat) {
        self.minimumColumnWidth = minimumColumnWidth
        self.maximumColumnWidth = maximumColumnWidth
        self.horizontalCellPadding = horizontalCellPadding
        self.verticalCellPadding = verticalCellPadding
        self.minimumRowHeight = minimumRowHeight
        assert(minimumColumnWidth >= 0 && maximumColumnWidth >= minimumColumnWidth && horizontalCellPadding >= 0 && verticalCellPadding >= 0 && minimumRowHeight >= 0 && maximumTextWidth > 0)
    }

    var maximumTextWidth: CGFloat {
        maximumColumnWidth - horizontalCellPadding * 2
    }

    func maximumTextWidth(accessoryWidth: CGFloat) -> CGFloat {
        max(1, maximumTextWidth - accessoryWidth)
    }

    func cellSize(for contentSize: CGSize, accessoryWidth: CGFloat) -> CGSize {
        CGSize(
            width: min(maximumColumnWidth, max(minimumColumnWidth, ceil(contentSize.width) + accessoryWidth + horizontalCellPadding * 2)),
            height: max(minimumRowHeight, ceil(contentSize.height) + verticalCellPadding * 2)
        )
    }
}

@MainActor
struct TableCellStyle {
    let theme: MarkdownTheme

    func styledText(from source: NSAttributedString, isHeader: Bool, alignment: RawTableColumnAlignment) -> NSAttributedString {
        guard let text = source.mutableCopy() as? NSMutableAttributedString else { return source }
        let range = NSRange(location: 0, length: text.length)
        if isHeader {
            text.enumerateAttribute(.font, in: range) { value, subRange, _ in
                let font = (value as? UIFont).map { $0 == theme.fonts.body ? theme.fonts.bold : RenderCaches.boldFont(for: $0) } ?? theme.fonts.bold
                text.addAttribute(.font, value: font, range: subRange)
            }
        }
        text.enumerateAttribute(.foregroundColor, in: range) { value, subRange, _ in
            if value == nil {
                text.addAttribute(.foregroundColor, value: theme.colors.body, range: subRange)
            }
        }
        applyParagraphStyle(to: text, alignment: alignment)
        return text
    }

    private func applyParagraphStyle(to text: NSMutableAttributedString, alignment: RawTableColumnAlignment) {
        let range = NSRange(location: 0, length: text.length)
        guard range.length > 0 else { return }
        let align: NSTextAlignment = switch alignment {
        case .center: .center
        case .right: .right
        case .left, .none: .left
        }
        let defaultStyle = RenderCaches.paragraphStyle(alignment: align, lineBreakMode: .byWordWrapping)
        var updates: [(NSRange, NSParagraphStyle)] = [], hasCustom = false
        text.enumerateAttribute(.paragraphStyle, in: range) { value, subRange, _ in
            if let existing = value as? NSParagraphStyle {
                hasCustom = true
                let style = existing.mutableCopy() as! NSMutableParagraphStyle
                style.alignment = align
                style.lineBreakMode = .byWordWrapping
                updates.append((subRange, style))
            } else {
                updates.append((subRange, defaultStyle))
            }
        }
        if !hasCustom {
            text.addAttribute(.paragraphStyle, value: defaultStyle, range: range)
        } else {
            for (subRange, style) in updates {
                text.addAttribute(.paragraphStyle, value: style, range: subRange)
            }
        }
    }
}

@MainActor
final class TableViewCellManager {
    private struct CellKey: Equatable {
        let source: NSAttributedString, isHeader: Bool, alignment: RawTableColumnAlignment
        let maximumTextWidth: CGFloat, accessoryWidth: CGFloat

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.isHeader == rhs.isHeader && lhs.alignment == rhs.alignment
                && lhs.maximumTextWidth == rhs.maximumTextWidth && lhs.accessoryWidth == rhs.accessoryWidth
                && (lhs.source === rhs.source || lhs.source.isEqual(to: rhs.source))
        }
    }

    private(set) var cells: [TextLabelView] = []
    private var records: [(key: CellKey, size: CGSize)?] = []
    private(set) var cellSizes: [CGSize] = [], widths: [CGFloat] = [], heights: [CGFloat] = []
    private var theme: MarkdownTheme = .default, numberOfColumns = 0
    private weak var delegate: TextLabelViewDelegate?
    private(set) var lastRestyledCellCount = 0

    func configureCells(
        for contents: [[NSAttributedString]], columnAlignments: [RawTableColumnAlignment] = [],
        headerAccessoryWidths: [CGFloat] = [], in columnViews: [UIView], metrics: TableLayoutMetrics
    ) {
        let rowCount = contents.count, colCount = contents.first?.count ?? 0
        guard contents.allSatisfy({ $0.count == colCount }), columnViews.count >= colCount else {
            assertionFailure("Markdown table rows and column views must match the column count.")
            resetLayout()
            return
        }
        let (requiredCount, overflow) = rowCount.multipliedReportingOverflow(by: colCount)
        guard !overflow else {
            assertionFailure("Markdown table cell count overflowed Int.")
            resetLayout()
            return
        }

        if colCount != numberOfColumns {
            records = Array(repeating: nil, count: records.count)
            numberOfColumns = colCount
        }
        cellSizes = Array(repeating: .zero, count: requiredCount)
        widths = Array(repeating: 0, count: colCount)
        heights = Array(repeating: 0, count: rowCount)
        trimSurplusCells(keeping: requiredCount)
        lastRestyledCellCount = 0

        for (row, rowContent) in contents.enumerated() {
            var rowHeight = metrics.minimumRowHeight
            for (col, cellString) in rowContent.enumerated() {
                let idx = row * colCount + col, isHeader = row == 0
                let size = createOrUpdateCell(
                    at: idx, with: cellString, isHeader: isHeader,
                    alignment: columnAlignments[safe: col] ?? .none,
                    accessoryWidth: isHeader ? max(0, headerAccessoryWidths[safe: col] ?? 0) : 0,
                    metrics: metrics, in: columnViews[col]
                )
                cellSizes[idx] = size
                rowHeight = max(rowHeight, size.height)
                widths[col] = max(widths[col], size.width)
            }
            heights[row] = rowHeight
        }
    }

    func setTheme(_ theme: MarkdownTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        records = Array(repeating: nil, count: records.count)
        cells.forEach { $0.selectionBackgroundColor = theme.colors.selectionBackground }
    }

    func setDelegate(_ delegate: TextLabelViewDelegate?) {
        self.delegate = delegate
        cells.forEach { $0.delegate = delegate }
    }

    private func createOrUpdateCell(
        at index: Int, with attributedText: NSAttributedString, isHeader: Bool, alignment: RawTableColumnAlignment,
        accessoryWidth: CGFloat, metrics: TableLayoutMetrics, in containerView: UIView
    ) -> CGSize {
        let cell: TextLabelView
        if index >= cells.count {
            let made = MarkdownTextLabelView()
            made.backgroundColor = .clear
            made.selectionBackgroundColor = theme.colors.selectionBackground
            made.delegate = delegate
            made.isSelectable = true
            cells.append(made)
            records.append(nil)
            cell = made
        } else {
            cell = cells[index]
        }
        if cell.superview !== containerView {
            containerView.addSubview(cell)
        }

        let maxWidth = metrics.maximumTextWidth(accessoryWidth: accessoryWidth)
        let key = CellKey(source: attributedText, isHeader: isHeader, alignment: alignment, maximumTextWidth: maxWidth, accessoryWidth: accessoryWidth)
        if let record = records[index], record.key == key {
            return record.size
        }

        lastRestyledCellCount += 1
        let styled = TableCellStyle(theme: theme).styledText(from: attributedText, isHeader: isHeader, alignment: alignment)
        if cell.preferredMaxLayoutWidth != maxWidth {
            cell.preferredMaxLayoutWidth = maxWidth
        }
        if !cell.attributedText.isEqual(to: styled) {
            cell.attributedText = styled
        }
        let size = metrics.cellSize(for: cell.intrinsicContentSize, accessoryWidth: accessoryWidth)
        let copied = attributedText.copy() as? NSAttributedString ?? attributedText
        records[index] = (CellKey(source: copied, isHeader: isHeader, alignment: alignment, maximumTextWidth: maxWidth, accessoryWidth: accessoryWidth), size)
        return size
    }

    private func trimSurplusCells(keeping count: Int) {
        guard cells.count > count else { return }
        cells[count...].forEach { $0.removeFromSuperview() }
        cells.removeSubrange(count...)
        if records.count > count {
            records.removeSubrange(count...)
        }
    }

    private func resetLayout() {
        trimSurplusCells(keeping: 0)
        records.removeAll()
        cellSizes.removeAll()
        widths.removeAll()
        heights.removeAll()
        numberOfColumns = 0
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
