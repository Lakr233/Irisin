import Foundation

public enum MarkdownInlineNode: Hashable, Sendable, Equatable, Codable {
    case text(String)
    case softBreak
    case lineBreak
    case code(String)
    case html(String)
    case emphasis(children: [MarkdownInlineNode])
    case strong(children: [MarkdownInlineNode])
    case strikethrough(children: [MarkdownInlineNode])
    case link(destination: String, children: [MarkdownInlineNode])
    case image(source: String, children: [MarkdownInlineNode])
}
