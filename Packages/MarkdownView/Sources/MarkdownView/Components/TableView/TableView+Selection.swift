struct TableCellPosition: Equatable { let row: Int, column: Int }

extension TableView {
    func configureSelectionGroup() {
        selectionGroup.delegate = self
        selectionGroup.separator = { [weak self] previous, next in
            guard let positions = self?.cellPositions, let prevRow = positions[ObjectIdentifier(previous)]?.row,
                  prevRow == positions[ObjectIdentifier(next)]?.row else { return "\n" }
            return "\t"
        }
    }

    func updateSelectionGroup() {
        let cells = cellViews, columns = max(1, display.rows.first?.count ?? 1)
        cellPositions = Dictionary(uniqueKeysWithValues: cells.enumerated().map {
            (ObjectIdentifier($0.element), TableCellPosition(row: $0.offset / columns, column: $0.offset % columns))
        })
        if !selectionGroup.labels.elementsEqual(cells, by: ===) {
            selectionGroup.labels = cells
        }
    }

    func selectedMarkdown() -> String? {
        var selected: [Int: [Int: String]] = [:]
        for seg in selectionGroup.selectedSegments {
            guard let pos = cellPositions[ObjectIdentifier(seg.label)] else { continue }
            let whole = seg.range.location == 0 && seg.range.length == seg.label.attributedText.length
            selected[pos.row, default: [:]][pos.column] = (whole ? sourceMarkdown(atDisplayRow: pos.row, column: pos.column) : nil)
                ?? seg.label.selectedAttributedText().map(TableExport.plainText) ?? ""
        }
        let cols = selected.values.flatMap(\.keys)
        guard let firstCol = cols.min(), let lastCol = cols.max() else { return nil }
        let range = firstCol ... lastCol
        var rows = selected.keys.sorted().map { row in range.map { selected[row]?[$0] ?? "" } }
        if selected[0] == nil, let header = display.rows.first {
            rows.insert(range.map { sourceMarkdown(atDisplayRow: 0, column: $0) ?? header[safe: $0].map(TableExport.plainText) ?? "" }, at: 0)
        }
        return TableExport.markdown(rows: rows, alignments: range.map { columnAlignments[safe: $0] ?? .none })
    }

    func sourceMarkdown(atDisplayRow row: Int, column: Int) -> String? {
        let srcRow = row == 0 ? 0 : display.sourceRowIndices[safe: row - 1].map { $0 + 1 }
        guard let srcRow, let cell = sourceRows?[safe: srcRow]?.cells[safe: column] else { return nil }
        return TableExport.markdownSource(cell.content)
    }

    fileprivate static var copyAsMarkdownTitle: String {
        String(localized: "Copy as Markdown", bundle: MarkdownViewStrings.bundle, comment: "Menu command that copies the selected table cells as a Markdown table.")
    }
}

extension TableView: TextSelectionGroupDelegate {
    func textSelectionGroup(_: TextSelectionGroup, didDragSelectionIn label: TextLabelView, at location: CGPoint) {
        scrollView.autoScrollHorizontally(toFollowDragAt: location, in: label)
        textSelectionDelegate?.textLabelView(label, didDragSelectionAt: location)
    }

    @available(iOS 16.0, *)
    func textSelectionGroup(_: TextSelectionGroup, editMenuForSuggestedActions suggestedActions: [UIMenuElement]) -> UIMenu? {
        let action = UIAction(title: Self.copyAsMarkdownTitle, image: UIImage(systemName: "tablecells")) { [weak self] _ in
            if let md = self?.selectedMarkdown() {
                FileExporter.copy(md)
            }
        }
        return UIMenu(children: suggestedActions + [action])
    }
}
