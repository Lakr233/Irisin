import Foundation
import MarkdownParser

/// Per-block attributed fragments cached across rebuilds, matched strictly on `(index, node)`
/// so identical blockquotes keep distinct `BlockquoteGroup` identities and identical code/table
/// blocks keep distinct context views.
struct BlockFragmentCache {
    struct Hit {
        let fragment: NSAttributedString
        let contextView: UIView?
    }

    private struct Entry {
        let node: MarkdownBlockNode
        let hit: Hit
    }

    private var entries: [Entry?] = []
    private var theme: MarkdownTheme?
    private var localeIdentifier: String?
    private var decorationKey: AnyHashable?

    init() {}

    init(theme: MarkdownTheme, content: MarkdownContent, decorationKey: AnyHashable? = nil) {
        self.theme = theme
        localeIdentifier = content.locale.identifier
        self.decorationKey = decorationKey
        entries.reserveCapacity(content.blocks.count)
    }

    func isUsable(with theme: MarkdownTheme, for content: MarkdownContent) -> Bool {
        self.theme == theme && localeIdentifier == content.locale.identifier
    }

    func isUsable(with theme: MarkdownTheme, for content: MarkdownContent, decorationKey: AnyHashable?) -> Bool {
        isUsable(with: theme, for: content) && self.decorationKey == decorationKey
    }

    func fragment(at index: Int, matching node: MarkdownBlockNode) -> NSAttributedString? {
        hit(at: index, matching: node)?.fragment
    }

    func hit(at index: Int, matching node: MarkdownBlockNode) -> Hit? {
        guard entries.indices.contains(index), let entry = entries[index], entry.node == node else { return nil }
        return entry.hit
    }

    mutating func record(_ fragment: NSAttributedString, contextView: UIView?, for node: MarkdownBlockNode) {
        entries.append(node.placesContextView && contextView == nil ? nil : Entry(node: node, hit: Hit(fragment: fragment, contextView: contextView)))
    }
}

extension MarkdownBlockNode {
    var placesContextView: Bool {
        switch self {
        case .codeBlock, .table: true
        default: false
        }
    }

    var isShareablePureBlock: Bool {
        switch self {
        case .paragraph, .heading, .bulletedList, .numberedList, .taskList, .blockquote: true
        case .codeBlock, .table, .thematicBreak: false
        }
    }
}
