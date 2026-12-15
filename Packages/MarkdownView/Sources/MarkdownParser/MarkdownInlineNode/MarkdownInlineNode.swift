import Foundation

public enum MarkdownInlineNode: Hashable, Sendable, Codable {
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

public extension MarkdownInlineNode {
    var children: [MarkdownInlineNode] {
        get {
            switch self {
            case let .emphasis(children), let .strong(children), let .strikethrough(children),
                 let .link(_, children), let .image(_, children): children
            default: []
            }
        }
        set {
            switch self {
            case .emphasis: self = .emphasis(children: newValue)
            case .strong: self = .strong(children: newValue)
            case .strikethrough: self = .strikethrough(children: newValue)
            case let .link(destination, _): self = .link(destination: destination, children: newValue)
            case let .image(source, _): self = .image(source: source, children: newValue)
            default: break
            }
        }
    }

    func collect<Result>(_ c: (MarkdownInlineNode) throws -> [Result]) rethrows -> [Result] {
        try children.collect(c) + c(self)
    }

    func rewrite(_ r: (MarkdownInlineNode) throws -> [MarkdownInlineNode]) rethrows -> [MarkdownInlineNode] {
        var inline = self
        inline.children = try children.rewrite(r)
        return try r(inline)
    }
}

public extension Sequence<MarkdownInlineNode> {
    func collect<Result>(_ c: (MarkdownInlineNode) throws -> [Result]) rethrows -> [Result] {
        try flatMap { try $0.collect(c) }
    }

    func rewrite(_ r: (MarkdownInlineNode) throws -> [MarkdownInlineNode]) rethrows -> [MarkdownInlineNode] {
        try flatMap { try $0.rewrite(r) }
    }
}
