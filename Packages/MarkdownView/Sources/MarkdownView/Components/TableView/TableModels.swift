enum TableViewMode: Equatable { case inline, sheet }

/// Inline truncation bounds: draws the header and first rows past `truncationThreshold` while copying keeps all rows.
struct TableRowLimit: Equatable {
    static let truncationThreshold = 100, maximumVisibleRows = 20
    let visibleRowCount: Int, hiddenRowCount: Int

    init(rowCount: Int, truncationThreshold: Int = Self.truncationThreshold, maximumVisibleRows: Int = Self.maximumVisibleRows) {
        let contentRows = max(0, rowCount - 1)
        visibleRowCount = contentRows > truncationThreshold ? min(contentRows, max(0, maximumVisibleRows)) : contentRows
        hiddenRowCount = contentRows - visibleRowCount
    }

    var isTruncated: Bool {
        hiddenRowCount > 0
    }

    func visibleRows<Row>(of rows: [Row]) -> [Row] {
        Array(rows.prefix(rows.isEmpty ? 0 : 1 + visibleRowCount))
    }
}

/// SF Symbols shared by table and code-block controls.
enum TableSymbol {
    static let copy = "doc.on.doc", copied = "checkmark", download = "arrow.down"
    static let sortAscending = "chevron.up", sortDescending = "chevron.down"
    static var expand: String {
        if #available(iOS 17, *) {
            "arrow.down.left.and.arrow.up.right"
        } else {
            "arrow.up.left.and.arrow.down.right"
        }
    }
}

enum TableHeaderAccessory {
    static let glyphSize: CGFloat = 14, spacing: CGFloat = 6
    static var width: CGFloat {
        glyphSize + spacing
    }
}

struct TableHeaderSlot: Equatable {
    let textFrame: CGRect, glyphFrame: CGRect

    init(columnFrame: CGRect, horizontalPadding: CGFloat, accessoryWidth: CGFloat) {
        let minX = columnFrame.minX + horizontalPadding, maxX = max(minX, columnFrame.maxX - horizontalPadding)
        let textMaxX = max(minX, maxX - accessoryWidth), glyph = TableHeaderAccessory.glyphSize
        textFrame = CGRect(x: minX, y: columnFrame.minY, width: textMaxX - minX, height: columnFrame.height)
        glyphFrame = CGRect(x: maxX - glyph, y: columnFrame.midY - glyph / 2, width: glyph, height: glyph)
    }
}

struct TableDisplay {
    let rows: [[NSAttributedString]], rowLimit: TableRowLimit
    let headerAccessoryWidths: [CGFloat], sourceRowIndices: [Int]

    @MainActor
    init(contents: [[NSAttributedString]], mode: TableViewMode, sort: TableSort?) {
        let cols = contents.first?.count ?? 0
        switch mode {
        case .inline:
            rowLimit = TableRowLimit(rowCount: contents.count)
            rows = rowLimit.visibleRows(of: contents)
            sourceRowIndices = Array(0 ..< rowLimit.visibleRowCount)
            headerAccessoryWidths = Array(repeating: 0, count: cols)
        case .sheet:
            rowLimit = TableRowLimit(rowCount: contents.count, truncationThreshold: .max)
            let body = Array(contents.dropFirst())
            let order = sort?.order(of: body.map { $0.map(\.string) }) ?? Array(body.indices)
            sourceRowIndices = order
            rows = contents.isEmpty ? [] : [contents[0]] + order.map { body[$0] }
            headerAccessoryWidths = Array(repeating: TableHeaderAccessory.width, count: cols)
        }
    }
}

struct TableSort: Equatable {
    enum Direction: Equatable { case ascending, descending }
    let column: Int, direction: Direction

    static func next(afterTapping column: Int, current: TableSort?) -> TableSort? {
        guard let current, current.column == column else { return .init(column: column, direction: .ascending) }
        return current.direction == .ascending ? .init(column: column, direction: .descending) : nil
    }

    @MainActor
    func order(of rows: [[String]]) -> [Int] {
        let keys = rows.map { SortKey($0.indices.contains(column) ? $0[column] : "") }
        return rows.indices.sorted { lhs, rhs in
            switch keys[lhs].compare(to: keys[rhs], direction: direction) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: lhs < rhs
            }
        }
    }
}

struct SortKey: Equatable {
    enum Value: Equatable { case empty, number(Double), text(String) }
    let value: Value

    @MainActor
    init(_ cell: String) {
        let text = cell.replacingOccurrences(of: TextLabel.Attachment.replacementText, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            value = .empty
        } else if let n = Self.number(in: text) {
            value = .number(n)
        } else {
            value = .text(text)
        }
    }

    static func number(in text: String) -> Double? {
        var s = Substring(text)
        if let first = s.first, "$€£¥￥".contains(first) {
            s = s.dropFirst()
        }
        if s.last == "%" {
            s = s.dropLast()
        }
        let normalized = String(s).replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "\u{2212}", with: "-").trimmingCharacters(in: .whitespaces)
        guard normalized.contains(where: \.isNumber), let n = Double(normalized), n.isFinite else { return nil }
        return n
    }

    func compare(to other: SortKey, direction: TableSort.Direction) -> ComparisonResult {
        let asc: ComparisonResult
        switch (value, other.value) {
        case (.empty, .empty): return .orderedSame
        case (.empty, _): return .orderedDescending
        case (_, .empty): return .orderedAscending
        case let (.number(l), .number(r)): asc = l < r ? .orderedAscending : (l > r ? .orderedDescending : .orderedSame)
        case (.number, .text): asc = .orderedAscending
        case (.text, .number): asc = .orderedDescending
        case let (.text(l), .text(r)): asc = l.localizedStandardCompare(r)
        }
        guard direction == .descending, asc != .orderedSame else { return asc }
        return asc == .orderedAscending ? .orderedDescending : .orderedAscending
    }
}
