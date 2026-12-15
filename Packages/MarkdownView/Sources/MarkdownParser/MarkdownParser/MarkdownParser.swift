import cmark_gfm
import cmark_gfm_extensions
import Foundation

public final class MarkdownParser: Sendable {
    private nonisolated(unsafe) static let defaultExtensions: [UnsafeMutablePointer<cmark_syntax_extension>] = {
        cmark_gfm_core_extensions_ensure_registered()
        return ["autolink", "strikethrough", "tagfilter", "tasklist", "table"].compactMap {
            let ext = cmark_find_syntax_extension($0)
            assert(ext != nil)
            return ext
        }
    }()

    public init() {}

    public struct ParseResult: Sendable {
        public let document: [MarkdownBlockNode]
    }

    public struct RootBlockRange: Sendable {
        public let type: MarkdownNodeType
        public let startIndex: String.Index
        public let endIndex: String.Index
    }

    public func parse(_ markdown: String) -> ParseResult {
        let blocks = withDocument(for: markdown) { root -> [MarkdownBlockNode] in
            guard let root else { assertionFailure(); return [] }
            assert(root.pointee.type == CMARK_NODE_DOCUMENT.rawValue)
            return specializeBlocks(root.blockChildren)
        }
        return .init(document: blocks)
    }

    public func parseBlockRange(_ markdown: String) -> [RootBlockRange] {
        withDocument(for: markdown) { root in
            guard let root else { assertionFailure(); return [] }
            assert(root.pointee.type == CMARK_NODE_DOCUMENT.rawValue)
            let utf8 = markdown.utf8, lf = UInt8(ascii: "\n")
            var currentLine = 1, lineStart = markdown.startIndex
            var lineEnd = utf8[lineStart...].firstIndex(of: lf) ?? markdown.endIndex

            func index(line: Int, column: Int, inclusiveEnd: Bool) -> String.Index? {
                if line < currentLine {
                    currentLine = 1
                    lineStart = markdown.startIndex
                    lineEnd = utf8[lineStart...].firstIndex(of: lf) ?? markdown.endIndex
                }
                while currentLine < line {
                    guard lineEnd < markdown.endIndex else { return inclusiveEnd ? markdown.endIndex : nil }
                    lineStart = utf8.index(after: lineEnd)
                    lineEnd = utf8[lineStart...].firstIndex(of: lf) ?? markdown.endIndex
                    currentLine += 1
                }
                let offset = inclusiveEnd ? column : column - 1
                if offset < 0 {
                    return lineStart
                }
                guard let target = utf8.index(lineStart, offsetBy: offset, limitedBy: lineEnd) else { return lineEnd }
                return target.samePosition(in: markdown) ?? lineEnd
            }

            return root.children.compactMap { block in
                let n = block.pointee
                guard let start = index(line: Int(n.start_line), column: Int(n.start_column), inclusiveEnd: false),
                      let end = index(line: Int(n.end_line), column: Int(n.end_column), inclusiveEnd: true)
                else { assertionFailure(); return nil }
                return RootBlockRange(type: block.nodeType, startIndex: start, endIndex: end)
            }
        }
    }

    private func withDocument<T>(for markdown: String, _ body: (UnsafeNode?) -> T) -> T {
        let parser = cmark_parser_new(CMARK_OPT_DEFAULT)!
        for ext in Self.defaultExtensions {
            cmark_parser_attach_syntax_extension(parser, ext)
        }
        let root = markdown.withCString {
            cmark_parser_feed(parser, $0, markdown.utf8.count)
            return cmark_parser_finish(parser)
        }
        cmark_parser_free(parser)
        defer {
            if let root {
                cmark_node_free(root)
            }
        }
        return body(root)
    }
}
