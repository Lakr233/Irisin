enum TableTitleText {
    static var table: String {
        String(localized: "Table", bundle: MarkdownViewStrings.bundle, comment: "Title of a table's bar.")
    }

    static func table(hiddenRowCount: Int) -> String {
        String(localized: "Table (\(hiddenRowCount) more rows not shown)", bundle: MarkdownViewStrings.bundle, comment: "Title of a long table's bar, counting the rows it does not draw.")
    }

    static var copy: String {
        String(localized: "Copy", bundle: MarkdownViewStrings.bundle, comment: "Button that copies a table or a code block.")
    }

    static var download: String {
        String(localized: "Download", bundle: MarkdownViewStrings.bundle, comment: "Button that saves a table or a code block as a file.")
    }

    static var expand: String {
        String(localized: "Expand", bundle: MarkdownViewStrings.bundle, comment: "Button that opens a table or a code block in a sheet.")
    }
}

final class TableTitleLabel: BarTextLabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        textColor = .secondaryLabel
        setTheme(.default)
        text = TableTitleText.table
    }

    func setTheme(_ theme: MarkdownTheme) {
        font = theme.fonts.footnote
    }

    var barHeight: CGFloat {
        lineHeight + TableTitleBar.verticalPadding * 2
    }

    func setHiddenRowCount(_ count: Int) {
        text = count > 0 ? TableTitleText.table(hiddenRowCount: count) : TableTitleText.table
    }
}

enum TableTitleBar {
    static let verticalPadding: CGFloat = 8, copyFeedbackDuration: TimeInterval = 1.5
    static let buttonWidth: CGFloat = 32
}

extension TableView {
    func makeTitleControl(symbol: String, title: String, handler: @escaping () -> Void) -> TableTapControl {
        let control = TableTapControl()
        control.setSymbol(symbol)
        control.setAccessibleTitle(title)
        control.handler = handler
        return control
    }

    func layoutTitleBar() {
        guard mode == .inline else { return }
        let height = titleHeight, glyph = TableHeaderAccessory.glyphSize, leading = tableViewPadding + layoutMetrics.horizontalCellPadding
        var trailing = bounds.width - tableViewPadding - 4
        for control in [expandControl, copyControl] {
            control.isHidden = trailing - TableTitleBar.buttonWidth < leading
            guard !control.isHidden else { continue }
            trailing -= TableTitleBar.buttonWidth
            control.applyFrame(CGRect(x: trailing, y: tableViewPadding, width: TableTitleBar.buttonWidth, height: height))
            control.glyphFrame = CGRect(x: (TableTitleBar.buttonWidth - glyph) / 2, y: (height - glyph) / 2, width: glyph, height: glyph)
        }
        let size = titleLabel.intrinsicContentSize
        titleLabel.applyFrame(CGRect(x: leading, y: tableViewPadding + (height - size.height) / 2, width: min(size.width, max(0, trailing - leading)), height: size.height))
    }

    var plainTextRows: [[String]] {
        contents.map { $0.map(TableExport.plainText) }
    }

    func markdown() -> String {
        let rows: [[String]] = if let sourceRows, sourceRows.count == contents.count,
                                  zip(sourceRows, contents).allSatisfy({ $0.cells.count == $1.count })
        {
            sourceRows.map { $0.cells.map { TableExport.markdownSource($0.content) } }
        } else {
            plainTextRows
        }
        return TableExport.markdown(rows: rows, alignments: columnAlignments)
    }

    func copyTable() {
        FileExporter.copy(markdown(), notify: true)
        copyControl.setSymbol(TableSymbol.copied)
        schedule(#selector(resetTableCopyFeedback), after: TableTitleBar.copyFeedbackDuration)
    }

    @objc func resetTableCopyFeedback() {
        cancelScheduled(#selector(resetTableCopyFeedback))
        copyControl.setSymbol(TableSymbol.copy)
    }
}
