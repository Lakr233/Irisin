import MarkdownParser

extension [MarkdownInlineNode] {
    @MainActor
    func render(theme: MarkdownTheme, context: MarkdownContent, decoration: TextBuilder.InlineTextDecoration? = nil) -> NSMutableAttributedString {
        var needsFixAttributes = false
        return render(theme: theme, context: context, decoration: decoration, needsFixAttributes: &needsFixAttributes)
    }

    @MainActor
    func render(theme: MarkdownTheme, context: MarkdownContent, decoration: TextBuilder.InlineTextDecoration? = nil, needsFixAttributes: inout Bool) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        for node in self {
            result.append(node.render(theme: theme, context: context, decoration: decoration, needsFixAttributes: &needsFixAttributes))
        }
        return result
    }
}

extension MarkdownInlineNode {
    @MainActor
    func render(theme: MarkdownTheme, context: MarkdownContent, decoration: TextBuilder.InlineTextDecoration? = nil) -> NSAttributedString {
        var needsFixAttributes = false
        return render(theme: theme, context: context, decoration: decoration, needsFixAttributes: &needsFixAttributes)
    }

    @MainActor
    func render(theme: MarkdownTheme, context: MarkdownContent, decoration: TextBuilder.InlineTextDecoration? = nil, needsFixAttributes: inout Bool) -> NSAttributedString {
        assert(Thread.isMainThread)

        func renderChildren(_ children: [MarkdownInlineNode], adding attributes: [NSAttributedString.Key: Any] = [:]) -> NSMutableAttributedString {
            let ans = children.render(theme: theme, context: context, decoration: decoration, needsFixAttributes: &needsFixAttributes)
            if !attributes.isEmpty {
                ans.addAttributes(attributes, range: NSRange(location: 0, length: ans.length))
            }
            return ans
        }

        switch self {
        case let .text(string):
            // Decorate after cache lookup so view-owned attachments never enter the shared cache.
            let rendered = context.cachedBodyText(string, theme: theme)
            guard let decoration else { return rendered }
            let decorated = decoration(rendered)
            if decorated !== rendered {
                needsFixAttributes = true
            }
            return decorated
        case .softBreak: return context.cachedBodyText(" ", theme: theme)
        case .lineBreak: return context.cachedBodyText("\n", theme: theme)
        case let .html(string) where InlineCode.isLineBreak(string): return RenderCaches.newline(font: theme.fonts.body)
        case let .code(string), let .html(string): return InlineCode.attributedString(string, theme: theme)
        case let .emphasis(children):
            return renderChildren(children, adding: [.underlineStyle: NSUnderlineStyle.thick.rawValue, .underlineColor: theme.colors.emphasis])
        case let .strong(children):
            let ans = renderChildren(children)
            let bodyFont = theme.fonts.body, boldBodyFont = theme.fonts.bold
            ans.enumerateAttribute(.font, in: NSRange(location: 0, length: ans.length)) { value, range, _ in
                let font = (value as? UIFont).flatMap { $0 == bodyFont ? nil : RenderCaches.boldFont(for: $0) } ?? boldBodyFont
                ans.addAttribute(.font, value: font, range: range)
            }
            return ans
        case let .strikethrough(children):
            return renderChildren(children, adding: [.strikethroughStyle: NSUnderlineStyle.thick.rawValue])
        case let .link(destination, children):
            return renderChildren(children, adding: [.link: destination, .foregroundColor: theme.colors.highlight])
        case let .image(source, _):
            if !source.utf8.allSatisfy({ $0 < 0x80 }) {
                needsFixAttributes = true
            }
            return NSAttributedString(string: source, attributes: [.link: source, .font: theme.fonts.body, .foregroundColor: theme.colors.body])
        }
    }
}
