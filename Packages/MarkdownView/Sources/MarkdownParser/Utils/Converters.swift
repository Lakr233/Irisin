import cmark_gfm
import cmark_gfm_extensions
import Foundation

typealias UnsafeNode = UnsafeMutablePointer<cmark_node>

extension MarkdownBlockNode {
    /// Converts one cmark node into block nodes, splitting lists that mix task
    /// and plain items into consecutive homogeneous segments.
    static func makeBlocks(unsafeNode: UnsafeNode) -> [MarkdownBlockNode] {
        switch unsafeNode.nodeType {
        case .blockquote:
            return [.blockquote(children: unsafeNode.blockChildren)]
        case .list:
            let isTight = cmark_node_get_list_tight(unsafeNode) != 0
            let listType = cmark_node_get_list_type(unsafeNode)
            var blocks: [MarkdownBlockNode] = [], taskItems: [RawTaskListItem] = [], plainItems: [RawListItem] = []
            var ordinal = Int(cmark_node_get_list_start(unsafeNode))

            func flush() {
                if !plainItems.isEmpty {
                    blocks.append(listType == CMARK_ORDERED_LIST
                        ? .numberedList(isTight: isTight, start: ordinal, items: plainItems)
                        : .bulletedList(isTight: isTight, items: plainItems))
                    ordinal += plainItems.count
                    plainItems.removeAll(keepingCapacity: true)
                } else if !taskItems.isEmpty {
                    blocks.append(.taskList(isTight: isTight, items: taskItems))
                    ordinal += taskItems.count
                    taskItems.removeAll(keepingCapacity: true)
                }
            }

            for child in unsafeNode.children {
                if child.isTaskListItem {
                    if !plainItems.isEmpty {
                        flush()
                    }
                    precondition(child.nodeType == .taskListItem || child.nodeType == .item, "Expected list item.")
                    taskItems.append(RawTaskListItem(isCompleted: cmark_gfm_extensions_get_tasklist_item_checked(child), children: child.blockChildren))
                } else {
                    if !taskItems.isEmpty {
                        flush()
                    }
                    precondition(child.nodeType == .item, "Expected list item.")
                    plainItems.append(RawListItem(children: child.blockChildren))
                }
            }
            flush()
            if !blocks.isEmpty {
                return blocks
            }
            switch listType {
            case CMARK_BULLET_LIST: return [.bulletedList(isTight: isTight, items: [])]
            case CMARK_ORDERED_LIST: return [.numberedList(isTight: isTight, start: ordinal, items: [])]
            default: fatalError("cmark reported a list node without a list type.")
            }
        case .codeBlock:
            let fenceInfo = cmark_node_get_fence_info(unsafeNode).map(String.init(cString:))
            return [.codeBlock(fenceInfo: fenceInfo, content: unsafeNode.literal ?? "")]
        case .htmlBlock:
            return [.codeBlock(fenceInfo: "html", content: unsafeNode.literal ?? "")]
        case .paragraph:
            return [.paragraph(content: unsafeNode.inlineChildren)]
        case .heading:
            return [.heading(level: Int(cmark_node_get_heading_level(unsafeNode)), content: unsafeNode.inlineChildren)]
        case .table:
            let rows = unsafeNode.children.map { row -> RawTableRow in
                precondition(row.nodeType == .tableRow || row.nodeType == .tableHead, "Expected table row.")
                return RawTableRow(cells: row.children.map { cell in
                    precondition(cell.nodeType == .tableCell, "Expected table cell.")
                    return RawTableCell(content: cell.inlineChildren)
                })
            }
            return [.table(columnAlignments: unsafeNode.tableAlignments, rows: rows)]
        case .thematicBreak:
            return [.thematicBreak]
        default:
            assertionFailure("Unhandled node type '\(unsafeNode.nodeType)' in BlockNode.")
            return []
        }
    }
}

extension MarkdownInlineNode {
    init?(unsafeNode: UnsafeNode) {
        switch unsafeNode.nodeType {
        case .text: self = .text(unsafeNode.literal ?? "")
        case .softBreak: self = .softBreak
        case .lineBreak: self = .lineBreak
        case .code: self = .code(unsafeNode.literal ?? "")
        case .html: self = .html(unsafeNode.literal ?? "")
        case .emphasis: self = .emphasis(children: unsafeNode.inlineChildren)
        case .strong: self = .strong(children: unsafeNode.inlineChildren)
        case .strikethrough: self = .strikethrough(children: unsafeNode.inlineChildren)
        case .link: self = .link(destination: unsafeNode.url ?? "", children: unsafeNode.inlineChildren)
        case .image: self = .image(source: unsafeNode.url ?? "", children: unsafeNode.inlineChildren)
        default:
            assertionFailure("Unhandled node type '\(unsafeNode.nodeType)' in InlineNode.")
            return nil
        }
    }
}

extension UnsafeNode {
    var nodeType: MarkdownNodeType {
        if pointee.extension == nil, let coreType = coreNodeType {
            return coreType
        }
        let typeString = String(cString: cmark_node_get_type_string(self))
        guard let nodeType = MarkdownNodeType(rawValue: typeString) else {
            fatalError("Unknown node type '\(typeString)' found.")
        }
        return nodeType
    }

    private var coreNodeType: MarkdownNodeType? {
        switch cmark_node_type(rawValue: UInt32(pointee.type)) {
        case CMARK_NODE_DOCUMENT: .document
        case CMARK_NODE_BLOCK_QUOTE: .blockquote
        case CMARK_NODE_LIST: .list
        case CMARK_NODE_ITEM: .item
        case CMARK_NODE_CODE_BLOCK: .codeBlock
        case CMARK_NODE_HTML_BLOCK: .htmlBlock
        case CMARK_NODE_CUSTOM_BLOCK: .customBlock
        case CMARK_NODE_PARAGRAPH: .paragraph
        case CMARK_NODE_HEADING: .heading
        case CMARK_NODE_THEMATIC_BREAK: .thematicBreak
        case CMARK_NODE_TEXT: .text
        case CMARK_NODE_SOFTBREAK: .softBreak
        case CMARK_NODE_LINEBREAK: .lineBreak
        case CMARK_NODE_CODE: .code
        case CMARK_NODE_HTML_INLINE: .html
        case CMARK_NODE_CUSTOM_INLINE: .customInline
        case CMARK_NODE_EMPH: .emphasis
        case CMARK_NODE_STRONG: .strong
        case CMARK_NODE_LINK: .link
        case CMARK_NODE_IMAGE: .image
        case CMARK_NODE_ATTRIBUTE: .inlineAttributes
        default: nil
        }
    }

    var children: UnsafeNodeSequence {
        .init(cmark_node_first_child(self))
    }

    var blockChildren: [MarkdownBlockNode] {
        children.flatMap(MarkdownBlockNode.makeBlocks(unsafeNode:))
    }

    var inlineChildren: [MarkdownInlineNode] {
        children.compactMap(MarkdownInlineNode.init(unsafeNode:))
    }

    var literal: String? {
        cmark_node_get_literal(self).map(String.init(cString:))
    }

    var url: String? {
        cmark_node_get_url(self).map(String.init(cString:))
    }

    var isTaskListItem: Bool {
        pointee.extension != nil && nodeType == .taskListItem
    }

    var tableAlignments: [RawTableColumnAlignment] {
        let columns = Int(cmark_gfm_extensions_get_table_columns(self))
        guard columns > 0, let alignments = cmark_gfm_extensions_get_table_alignments(self) else { return [] }
        return (0 ..< columns).map { RawTableColumnAlignment(rawValue: Character(UnicodeScalar(alignments[$0]))) ?? .none }
    }
}

public enum MarkdownNodeType: String, Sendable {
    case document, list, item, paragraph, heading, text, code, strong, link, image, strikethrough, table
    case blockquote = "block_quote", codeBlock = "code_block", htmlBlock = "html_block", customBlock = "custom_block"
    case thematicBreak = "thematic_break", softBreak = "softbreak", lineBreak = "linebreak", html = "html_inline"
    case customInline = "custom_inline", emphasis = "emph", inlineAttributes = "attribute"
    case none = "NONE", unknown = "<unknown>"
    case tableHead = "table_header", tableRow = "table_row", tableCell = "table_cell", taskListItem = "tasklist"
}

struct UnsafeNodeSequence: Sequence, IteratorProtocol {
    private var node: UnsafeNode?
    init(_ node: UnsafeNode?) {
        self.node = node
    }

    mutating func next() -> UnsafeNode? {
        guard let current = node else { return nil }
        node = cmark_node_next(current)
        return current
    }
}
