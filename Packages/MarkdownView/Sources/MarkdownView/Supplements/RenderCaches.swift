import LRUCache

extension LRUCache {
    func getOrSet(_ key: Key, build: () -> Value) -> Value {
        if let cached = value(forKey: key) {
            return cached
        }
        let built = build()
        setValue(built, forKey: key)
        return built
    }
}

@MainActor
enum RenderCaches {
    private struct FontKey: Hashable, @unchecked Sendable { let font: UIFont }
    private static let boldFontCache = LRUCache<FontKey, UIFont>(countLimit: 128)
    private static let paragraphStyleCache = LRUCache<ParagraphStyleKey, NSParagraphStyle>(countLimit: 256)
    private static let listMarkerCache = LRUCache<ListMarkerKey, [(theme: MarkdownTheme, value: NSAttributedString)]>(countLimit: 256)
    private static let newlineCache = LRUCache<FontKey, NSAttributedString>(countLimit: 64)

    static func boldFont(for font: UIFont) -> UIFont {
        boldFontCache.getOrSet(FontKey(font: font)) {
            let traits = font.fontDescriptor.symbolicTraits.union(.traitBold)
            return font.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: 0) } ?? font
        }
    }

    struct ParagraphStyleKey: Hashable, Sendable {
        var paragraphSpacing: CGFloat = 0, paragraphSpacingBefore: CGFloat = 0, lineSpacing: CGFloat = 0
        var firstLineHeadIndent: CGFloat = 0, headIndent: CGFloat = 0, minimumLineHeight: CGFloat = 0
        var alignment: NSTextAlignment = .natural
        var lineBreakMode: NSLineBreakMode = .byWordWrapping
    }

    static func paragraphStyle(
        paragraphSpacing: CGFloat = 0, paragraphSpacingBefore: CGFloat = 0, lineSpacing: CGFloat = 0,
        firstLineHeadIndent: CGFloat = 0, headIndent: CGFloat = 0, minimumLineHeight: CGFloat = 0,
        alignment: NSTextAlignment = .natural, lineBreakMode: NSLineBreakMode = .byWordWrapping
    ) -> NSParagraphStyle {
        let key = ParagraphStyleKey(
            paragraphSpacing: paragraphSpacing, paragraphSpacingBefore: paragraphSpacingBefore, lineSpacing: lineSpacing,
            firstLineHeadIndent: firstLineHeadIndent, headIndent: headIndent, minimumLineHeight: minimumLineHeight,
            alignment: alignment, lineBreakMode: lineBreakMode
        )
        return paragraphStyleCache.getOrSet(key) {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacing = paragraphSpacing
            style.paragraphSpacingBefore = paragraphSpacingBefore
            style.lineSpacing = lineSpacing
            style.firstLineHeadIndent = firstLineHeadIndent
            style.headIndent = headIndent
            style.minimumLineHeight = minimumLineHeight
            style.alignment = alignment
            style.lineBreakMode = lineBreakMode
            return style.copy() as! NSParagraphStyle
        }
    }

    private struct ListMarkerKey: Hashable, @unchecked Sendable {
        let mark: MarkLineDrawingAction.Mark
        let depth: Int
        let bodyFont: UIFont
        let footnoteFont: UIFont
        let bodyColor: UIColor
    }

    static func listMarker(
        mark: MarkLineDrawingAction.Mark, depth: Int, markerText: String, theme: MarkdownTheme,
        drawing: @escaping (CGContext, CTLine, CGPoint) -> Void
    ) -> NSAttributedString {
        let key = ListMarkerKey(mark: mark, depth: depth, bodyFont: theme.fonts.body, footnoteFont: theme.fonts.footnote, bodyColor: theme.colors.body)
        var entries = listMarkerCache.value(forKey: key) ?? []
        if let match = entries.first(where: { $0.theme == theme }) {
            return match.value
        }
        let built = NSMutableAttributedString(string: TextLabel.Attachment.replacementText, attributes: [
            .font: theme.fonts.body,
            .litextAttachment: TextLabel.Attachment.hold(attrString: NSAttributedString(string: markerText)),
            .litextLineDrawingAction: MarkLineDrawingAction(mark: mark, theme: theme, owner: nil, action: drawing),
        ])
        built.fixAttributes(in: NSRange(location: 0, length: built.length))
        let immutable = built.copy() as! NSAttributedString
        if entries.count >= 4 {
            entries.removeFirst()
        }
        entries.append((theme, immutable))
        listMarkerCache.setValue(entries, forKey: key)
        return immutable
    }

    static func newline(font: UIFont) -> NSAttributedString {
        newlineCache.getOrSet(FontKey(font: font)) {
            let built = NSMutableAttributedString(string: "\n", attributes: [.font: font])
            built.fixAttributes(in: NSRange(location: 0, length: built.length))
            return built.copy() as! NSAttributedString
        }
    }
}
