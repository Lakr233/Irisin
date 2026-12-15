//
//  TableViewCellManager.swift
//  MarkdownView
//
//  Created by ktiays on 2025/1/27.
//  Copyright (c) 2025 ktiays. All rights reserved.
//

import Litext
import MarkdownParser
import UIKit

struct TableLayoutMetrics: Equatable {
    let minimumColumnWidth: CGFloat
    let maximumColumnWidth: CGFloat
    let horizontalCellPadding: CGFloat
    let verticalCellPadding: CGFloat
    let minimumRowHeight: CGFloat

    static let compact = TableLayoutMetrics(
        minimumColumnWidth: 88,
        maximumColumnWidth: 280,
        horizontalCellPadding: 9,
        verticalCellPadding: 7,
        minimumRowHeight: 38
    )

    var maximumTextWidth: CGFloat {
        maximumColumnWidth - horizontalCellPadding * 2
    }

    func validate() {
        precondition(minimumColumnWidth >= 0)
        precondition(maximumColumnWidth >= minimumColumnWidth)
        precondition(horizontalCellPadding >= 0)
        precondition(verticalCellPadding >= 0)
        precondition(minimumRowHeight >= 0)
        precondition(maximumTextWidth > 0)
    }
}

@MainActor
final class TableViewCellManager {
    // MARK: - Properties

    private(set) var cells: [TextLabelView] = []
    private(set) var cellSizes: [CGSize] = []
    private(set) var widths: [CGFloat] = []
    private(set) var heights: [CGFloat] = []
    private var theme: MarkdownTheme = .default
    private weak var delegate: TextLabelViewDelegate?

    // MARK: - Cell Configuration

    /// Lays `contents` out one cell per entry, row by row. Each cell is
    /// added to its column's view in `columnViews`.
    func configureCells(
        for contents: [[NSAttributedString]],
        columnAlignments: [RawTableColumnAlignment] = [],
        in columnViews: [UIView],
        metrics: TableLayoutMetrics
    ) {
        metrics.validate()

        let numberOfRows = contents.count
        let numberOfColumns = contents.first?.count ?? 0
        guard contents.allSatisfy({ $0.count == numberOfColumns }) else {
            assertionFailure("Markdown table rows must have a consistent column count.")
            resetLayout()
            return
        }
        guard columnViews.count >= numberOfColumns else {
            assertionFailure("Every Markdown table column needs a view for its cells.")
            resetLayout()
            return
        }

        let (requiredCellCount, countOverflow) = numberOfRows.multipliedReportingOverflow(
            by: numberOfColumns
        )
        guard !countOverflow else {
            assertionFailure("Markdown table cell count overflowed Int.")
            resetLayout()
            return
        }
        cellSizes = Array(repeating: .zero, count: requiredCellCount)
        widths = Array(repeating: 0, count: numberOfColumns)
        heights = Array(repeating: 0, count: numberOfRows)
        trimSurplusCells(keeping: requiredCellCount)

        for (row, rowContent) in contents.enumerated() {
            var rowHeight = metrics.minimumRowHeight

            for (column, cellString) in rowContent.enumerated() {
                let index = row * numberOfColumns + column
                let cellSize = createOrUpdateCell(
                    at: index,
                    with: cellString,
                    isHeader: row == 0,
                    alignment: columnAlignments[safe: column] ?? .none,
                    metrics: metrics,
                    in: columnViews[column]
                )
                cellSizes[index] = cellSize
                rowHeight = max(rowHeight, cellSize.height)
                widths[column] = max(widths[column], cellSize.width)
            }

            heights[row] = rowHeight
        }
    }

    // MARK: - Public Methods

    func setTheme(_ theme: MarkdownTheme) {
        guard self.theme != theme else { return }
        self.theme = theme
        cells.forEach { $0.selectionBackgroundColor = theme.colors.selectionBackground }
    }

    func setDelegate(_ delegate: TextLabelViewDelegate?) {
        self.delegate = delegate
        cells.forEach { $0.delegate = delegate }
    }

    // MARK: - Private Methods

    private func createOrUpdateCell(
        at index: Int,
        with attributedText: NSAttributedString,
        isHeader: Bool,
        alignment: RawTableColumnAlignment,
        metrics: TableLayoutMetrics,
        in containerView: UIView
    ) -> CGSize {
        let cell: TextLabelView

        if index >= cells.count {
            cell = MarkdownTextLabelView()
            cell.backgroundColor = .clear
            cell.selectionBackgroundColor = theme.colors.selectionBackground
            cell.delegate = delegate
            cell.isSelectable = true
            cells.append(cell)
        } else {
            cell = cells[index]
        }
        if cell.superview !== containerView {
            containerView.addSubview(cell)
        }

        let maximumTextWidth = max(1, metrics.maximumTextWidth)
        let styledText = TableCellStyle(theme: theme).styledText(
            from: attributedText,
            isHeader: isHeader,
            alignment: alignment
        )
        cell.isSelectable = true
        if cell.preferredMaxLayoutWidth != maximumTextWidth {
            cell.preferredMaxLayoutWidth = maximumTextWidth
        }
        if !cell.attributedText.isEqual(to: styledText) {
            cell.attributedText = styledText
        }
        return calculateCellSize(for: cell, metrics: metrics)
    }

    private func trimSurplusCells(keeping requiredCellCount: Int) {
        guard cells.count > requiredCellCount else { return }
        for index in stride(from: cells.count - 1, through: requiredCellCount, by: -1) {
            cells[index].removeFromSuperview()
            cells.remove(at: index)
        }
    }

    private func resetLayout() {
        trimSurplusCells(keeping: 0)
        cellSizes.removeAll()
        widths.removeAll()
        heights.removeAll()
    }

    private func calculateCellSize(
        for cell: TextLabelView,
        metrics: TableLayoutMetrics
    ) -> CGSize {
        let contentSize = cell.intrinsicContentSize
        let paddedWidth = ceil(contentSize.width) + metrics.horizontalCellPadding * 2
        let paddedHeight = ceil(contentSize.height) + metrics.verticalCellPadding * 2
        return CGSize(
            width: min(
                metrics.maximumColumnWidth,
                max(metrics.minimumColumnWidth, paddedWidth)
            ),
            height: max(metrics.minimumRowHeight, paddedHeight)
        )
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        guard indices.contains(index) else { return nil }
        return self[index]
    }
}
