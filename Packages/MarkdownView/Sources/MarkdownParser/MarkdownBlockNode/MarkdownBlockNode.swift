import Foundation

public enum MarkdownBlockNode: Hashable, Sendable, Codable {
    case blockquote(children: [MarkdownBlockNode])
    case bulletedList(isTight: Bool, items: [RawListItem])
    case numberedList(isTight: Bool, start: Int, items: [RawListItem])
    case taskList(isTight: Bool, items: [RawTaskListItem])
    case codeBlock(fenceInfo: String?, content: String)
    case paragraph(content: [MarkdownInlineNode])
    case heading(level: Int, content: [MarkdownInlineNode])
    case table(columnAlignments: [RawTableColumnAlignment], rows: [RawTableRow])
    case thematicBreak
}

public extension MarkdownBlockNode {
    var children: [MarkdownBlockNode] {
        switch self {
        case let .blockquote(children): children
        case let .bulletedList(_, items), let .numberedList(_, _, items): items.flatMap(\.children)
        case let .taskList(_, items): items.flatMap(\.children)
        default: []
        }
    }

    var isParagraph: Bool {
        if case .paragraph = self {
            true
        } else {
            false
        }
    }

    func rewrite(_ r: (MarkdownBlockNode) throws -> [MarkdownBlockNode]) rethrows -> [MarkdownBlockNode] {
        switch self {
        case let .blockquote(children):
            try r(.blockquote(children: children.rewrite(r)))
        case let .bulletedList(isTight, items):
            try r(.bulletedList(isTight: isTight, items: items.map { try RawListItem(children: $0.children.rewrite(r)) }))
        case let .numberedList(isTight, start, items):
            try r(.numberedList(isTight: isTight, start: start, items: items.map { try RawListItem(children: $0.children.rewrite(r)) }))
        case let .taskList(isTight, items):
            try r(.taskList(isTight: isTight, items: items.map { try RawTaskListItem(isCompleted: $0.isCompleted, children: $0.children.rewrite(r)) }))
        default:
            try r(self)
        }
    }

    func rewrite(_ r: (MarkdownInlineNode) throws -> [MarkdownInlineNode]) rethrows -> [MarkdownBlockNode] {
        try rewrite { (block: MarkdownBlockNode) -> [MarkdownBlockNode] in
            switch block {
            case let .paragraph(content): try [.paragraph(content: content.rewrite(r))]
            case let .heading(level, content): try [.heading(level: level, content: content.rewrite(r))]
            case let .table(columnAlignments, rows):
                try [.table(columnAlignments: columnAlignments, rows: rows.map {
                    try RawTableRow(cells: $0.cells.map { try RawTableCell(content: $0.content.rewrite(r)) })
                })]
            default: [block]
            }
        }
    }
}

public extension Sequence<MarkdownBlockNode> {
    func rewrite(_ r: (MarkdownBlockNode) throws -> [MarkdownBlockNode]) rethrows -> [MarkdownBlockNode] {
        try flatMap { try $0.rewrite(r) }
    }

    func rewrite(_ r: (MarkdownInlineNode) throws -> [MarkdownInlineNode]) rethrows -> [MarkdownBlockNode] {
        try flatMap { try $0.rewrite(r) }
    }
}

public struct RawListItem: Hashable, Sendable, Codable {
    public let children: [MarkdownBlockNode]
    public init(children: [MarkdownBlockNode]) {
        self.children = children
    }
}

public struct RawTaskListItem: Hashable, Sendable, Codable {
    public let isCompleted: Bool
    public let children: [MarkdownBlockNode]
    public init(isCompleted: Bool, children: [MarkdownBlockNode]) {
        self.isCompleted = isCompleted
        self.children = children
    }
}

public enum RawTableColumnAlignment: Character, Sendable, Codable {
    case none = "\0", left = "l", center = "c", right = "r"
}

public struct RawTableRow: Hashable, Sendable, Codable {
    public let cells: [RawTableCell]
    public init(cells: [RawTableCell]) {
        self.cells = cells
    }
}

public struct RawTableCell: Hashable, Sendable, Codable {
    public let content: [MarkdownInlineNode]
    public init(content: [MarkdownInlineNode]) {
        self.content = content
    }
}

package struct FlattenedListItem: Hashable, Sendable {
    package let depth: Int
    package let ordered: Bool
    package let index: Int
    package let isTask: Bool
    package let isDone: Bool
    package let showsMarker: Bool
    package let siblingIndices: ClosedRange<Int>
    package let paragraph: [MarkdownInlineNode]
}

package extension MarkdownBlockNode {
    func flattenedListItems(depth: Int = 0) -> [FlattenedListItem] {
        var result: [FlattenedListItem] = []
        appendFlattenedListItems(depth: depth, into: &result)
        return result
    }

    private func appendFlattenedListItems(depth: Int, into result: inout [FlattenedListItem]) {
        let items: [(isDone: Bool?, children: [MarkdownBlockNode])]
        let ordered: Bool
        var index = 0
        switch self {
        case let .bulletedList(_, list): (items, ordered) = (list.map { (nil, $0.children) }, false)
        case let .numberedList(_, start, list): (items, ordered, index) = (list.map { (nil, $0.children) }, true, start)
        case let .taskList(_, list): (items, ordered) = (list.map { ($0.isCompleted, $0.children) }, false)
        default: return
        }
        let siblingIndices = index ... index + max(items.count - 1, 0)
        for item in items {
            var isFirst = true
            for child in item.children {
                switch child {
                case let .paragraph(content):
                    result.append(FlattenedListItem(
                        depth: depth, ordered: ordered, index: index,
                        isTask: item.isDone != nil, isDone: item.isDone ?? false,
                        showsMarker: isFirst, siblingIndices: siblingIndices, paragraph: content
                    ))
                    isFirst = false
                case .bulletedList, .numberedList, .taskList:
                    child.appendFlattenedListItems(depth: depth + 1, into: &result)
                default: break
                }
            }
            index += 1
        }
    }
}
