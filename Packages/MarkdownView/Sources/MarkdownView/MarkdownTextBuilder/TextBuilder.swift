import CoreText
import Foundation
import Litext
import MarkdownParser

@MainActor
struct TextBuilder {
    typealias InlineTextDecoration = (NSAttributedString) -> NSAttributedString

    struct BuildResult {
        let document: NSAttributedString
        let subviews: [UIView]
        let fragmentCache: BlockFragmentCache
        let hasBlockquotes: Bool
    }

    private let context: MarkdownContent
    private let theme: MarkdownTheme
    private let viewProvider: ReusableViewProvider
    private weak var thematicBreakOwner: MarkdownTextView?
    private let fragmentCache: BlockFragmentCache
    private let ownerIdentifier: ObjectIdentifier?
    private let ownedContextViews: Set<ObjectIdentifier>
    private let inlineTextDecoration: InlineTextDecoration?
    private let decorationCacheKey: AnyHashable?

    private init(
        context: MarkdownContent,
        theme: MarkdownTheme,
        viewProvider: ReusableViewProvider,
        thematicBreakOwner: MarkdownTextView? = nil,
        fragmentCache: BlockFragmentCache = .init(),
        ownerIdentifier: ObjectIdentifier? = nil,
        ownedContextViews: Set<ObjectIdentifier> = [],
        inlineTextDecoration: InlineTextDecoration? = nil,
        decorationCacheKey: AnyHashable?
    ) {
        self.context = context
        self.theme = theme
        self.viewProvider = viewProvider
        self.thematicBreakOwner = thematicBreakOwner
        self.fragmentCache = fragmentCache
        self.ownerIdentifier = ownerIdentifier
        self.ownedContextViews = ownedContextViews
        self.inlineTextDecoration = inlineTextDecoration
        self.decorationCacheKey = decorationCacheKey
    }

    static func build(view: MarkdownTextView, viewProvider: ReusableViewProvider, ownedContextViews: [UIView] = []) -> BuildResult {
        let theme = view.theme
        let decoration: InlineTextDecoration? = view.usesDefaultInlineDecoration ? nil : { [weak view] in view?.decorate(inlineText: $0, theme: theme) ?? $0 }
        let builder = TextBuilder(
            context: view.content,
            theme: theme,
            viewProvider: viewProvider,
            thematicBreakOwner: view,
            fragmentCache: view.blockFragmentCache,
            ownerIdentifier: ObjectIdentifier(view),
            ownedContextViews: ownedContextViews.isEmpty ? [] : Set(ownedContextViews.map(ObjectIdentifier.init)),
            inlineTextDecoration: decoration,
            decorationCacheKey: view.effectiveInlineDecorationCacheKey
        )
        return builder.build()
    }

    static func prewarm(content: MarkdownContent, theme: MarkdownTheme, decorationKey: AnyHashable) {
        let builder = TextBuilder(context: content, theme: theme, viewProvider: ReusableViewProvider(), decorationCacheKey: decorationKey)
        if content.blocks.allSatisfy(\.isShareablePureBlock) {
            _ = builder.build()
            return
        }
        var pureSlots = [NSAttributedString?](repeating: nil, count: content.blocks.count)
        var dummySubviews = [UIView]()
        for (index, node) in content.blocks.enumerated() where node.isShareablePureBlock {
            var needsFix = false
            let built = builder.processBlock(node, subviews: &dummySubviews, needsFixAttributes: &needsFix)
            if needsFix, let mutable = built as? NSMutableAttributedString {
                mutable.fixAttributes(in: NSRange(location: 0, length: mutable.length))
                pureSlots[index] = mutable.copy() as? NSAttributedString ?? mutable
            } else {
                pureSlots[index] = built.copy() as? NSAttributedString ?? built
            }
        }
        content.storeRender(.pureBlocks(pureSlots), theme: theme, decorationKey: decorationKey)
    }

    private func build() -> BuildResult {
        let nodes = context.blocks
        let text = NSMutableAttributedString()
        var subviews = [UIView]()
        var nextCache = BlockFragmentCache(theme: theme, content: context, decorationKey: decorationCacheKey)
        let hits = reusableHits(for: nodes)
        var fragments = [NSAttributedString]()
        fragments.reserveCapacity(nodes.count)
        var contextViews = [UIView?]()
        contextViews.reserveCapacity(nodes.count)
        var rangesNeedingFix = [(slot: Int, range: NSRange)]()
        var hasBlockquotes = false
        var canCacheWholeDocument = decorationCacheKey != nil
        var cachedPureSlotsUpdated = false
        var pureSlots = [NSAttributedString?](repeating: nil, count: nodes.count)

        text.beginEditing()
        for (index, node) in nodes.enumerated() {
            if case .blockquote = node {
                hasBlockquotes = true
            }
            if !node.isShareablePureBlock {
                canCacheWholeDocument = false
            }

            if let hit = hits[index] {
                text.append(hit.fragment)
                fragments.append(hit.fragment)
                contextViews.append(hit.contextView)
                if node.isShareablePureBlock {
                    pureSlots[index] = hit.fragment
                }
                if let contextView = hit.contextView {
                    subviews.append(contextView)
                }
                continue
            }

            if let decorationCacheKey, node.isShareablePureBlock,
               let cachedPure = context.cachedPureBlock(at: index, theme: theme, decorationKey: decorationCacheKey)
            {
                text.append(cachedPure)
                fragments.append(cachedPure)
                contextViews.append(nil)
                pureSlots[index] = cachedPure
                continue
            }

            let start = text.length
            let subviewCount = subviews.count
            var needsFix = false
            let built = processBlock(node, subviews: &subviews, needsFixAttributes: &needsFix)
            text.append(built)
            if needsFix {
                rangesNeedingFix.append((fragments.count, NSRange(location: start, length: built.length)))
            }
            fragments.append(built)
            if node.isShareablePureBlock {
                pureSlots[index] = built
                cachedPureSlotsUpdated = true
            }
            contextViews.append(subviews.count > subviewCount ? subviews.last : nil)
        }

        if !rangesNeedingFix.isEmpty {
            for run in Self.coalesced(rangesNeedingFix.map(\.range)) {
                text.fixAttributes(in: run)
            }
            for (slot, range) in rangesNeedingFix {
                let resolved = text.attributedSubstring(from: range)
                fragments[slot] = resolved
                if nodes[slot].isShareablePureBlock {
                    pureSlots[slot] = resolved
                }
            }
        }
        text.endEditing()

        for (index, node) in nodes.enumerated() {
            nextCache.record(fragments[index], contextView: contextViews[index], for: node)
        }

        let finalDocument: NSAttributedString
        if let decorationCacheKey, canCacheWholeDocument, subviews.isEmpty, !nodes.isEmpty {
            let immutable = text.copy() as! NSAttributedString
            context.storeRender(.document(.init(document: immutable, fragmentCache: nextCache, hasBlockquotes: hasBlockquotes)), theme: theme, decorationKey: decorationCacheKey)
            finalDocument = immutable
        } else {
            if let decorationCacheKey, cachedPureSlotsUpdated {
                context.storeRender(.pureBlocks(pureSlots), theme: theme, decorationKey: decorationCacheKey)
            }
            finalDocument = text
        }

        return BuildResult(document: finalDocument, subviews: subviews, fragmentCache: nextCache, hasBlockquotes: hasBlockquotes)
    }

    // MARK: - Block Reuse

    private func reusableHits(for nodes: [MarkdownBlockNode]) -> [BlockFragmentCache.Hit?] {
        var hits = [BlockFragmentCache.Hit?](repeating: nil, count: nodes.count)
        guard fragmentCache.isUsable(with: theme, for: context, decorationKey: decorationCacheKey) else { return hits }
        for (index, node) in nodes.enumerated() {
            guard let hit = fragmentCache.hit(at: index, matching: node) else { continue }
            if let contextView = hit.contextView {
                guard ownedContextViews.contains(ObjectIdentifier(contextView)),
                      Self.stillMatches(contextView, fragment: hit.fragment),
                      viewProvider.withdraw(contextView)
                else { continue }
            }
            hits[index] = hit
        }
        return hits
    }

    private static func stillMatches(_ view: UIView, fragment: NSAttributedString) -> Bool {
        var attachment: ContextViewAttachment?
        var placed: UIView?
        fragment.enumerateAttributes(in: NSRange(location: 0, length: fragment.length), options: []) { attributes, _, stop in
            guard let found = attributes[.litextAttachment] as? ContextViewAttachment else { return }
            attachment = found
            placed = attributes[.contextView] as? UIView
            stop.pointee = true
        }
        guard let attachment, placed === view else { return false }
        if let codeView = view as? CodeView {
            return attachment.appearance == .of(codeView)
        }
        if let tableView = view as? TableView {
            return attachment.appearance == .of(tableView)
        }
        return false
    }

    private static func coalesced(_ ranges: [NSRange]) -> [NSRange] {
        var merged = [NSRange]()
        for range in ranges where range.length > 0 {
            if let last = merged.last, last.upperBound == range.location {
                merged[merged.count - 1] = NSRange(location: last.location, length: last.length + range.length)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    // MARK: - Block Processing

    private func processBlock(_ node: MarkdownBlockNode, subviews: inout [UIView], needsFixAttributes: inout Bool) -> NSAttributedString {
        switch node {
        case let .heading(_, contents): processHeading(contents: contents, needsFixAttributes: &needsFixAttributes)
        case let .paragraph(contents): processParagraph(contents: contents, needsFixAttributes: &needsFixAttributes)
        case .bulletedList, .numberedList, .taskList: processList(node, needsFixAttributes: &needsFixAttributes)
        case .thematicBreak: processThematicBreak()
        case let .codeBlock(language, content): processCodeBlock(language: language, content: content, subviews: &subviews)
        case let .blockquote(children): processBlockquote(children, needsFixAttributes: &needsFixAttributes)
        case let .table(columnAlignments, rows): processTable(columnAlignments: columnAlignments, rows: rows, subviews: &subviews)
        }
    }

    private func processHeading(contents: [MarkdownInlineNode], needsFixAttributes: inout Bool) -> NSAttributedString {
        let style = RenderCaches.paragraphStyle(paragraphSpacing: theme.spacings.paragraph, paragraphSpacingBefore: theme.spacings.headingBefore, lineSpacing: 4)
        return paragraph(style: style) {
            let string = contents.render(theme: theme, context: context, decoration: inlineTextDecoration, needsFixAttributes: &needsFixAttributes)
            string.enumerateAttribute(.font, in: NSRange(location: 0, length: string.length), options: []) { value, range, _ in
                guard (value as? UIFont) != theme.fonts.codeInline else { return }
                string.addAttribute(.font, value: theme.fonts.title, range: range)
            }
            MarkdownContentLocale.resolveFonts(in: string, fallbackLocale: context.locale)
            return string
        }
    }

    private func processParagraph(contents: [MarkdownInlineNode], needsFixAttributes: inout Bool) -> NSAttributedString {
        paragraph(style: RenderCaches.paragraphStyle(paragraphSpacing: theme.spacings.paragraph, lineSpacing: 4)) {
            let rendered = contents.render(theme: theme, context: context, decoration: inlineTextDecoration, needsFixAttributes: &needsFixAttributes)
            return rendered.length == 0 ? NSMutableAttributedString(string: " ", attributes: [.font: theme.fonts.body]) : rendered
        }
    }

    private func processThematicBreak() -> NSAttributedString {
        paragraph(style: RenderCaches.paragraphStyle(paragraphSpacing: theme.spacings.paragraph, lineSpacing: 4)) {
            NSMutableAttributedString(string: TextLabel.Attachment.replacementText, attributes: [
                .font: theme.fonts.body,
                .litextAttachment: TextLabel.Attachment.hold(attrString: NSAttributedString(string: "\n\n")),
                .litextLineDrawingAction: MarkLineDrawingAction(mark: .thematicBreak, theme: theme, owner: ownerIdentifier) { [weak owner = thematicBreakOwner] in
                    Self.drawThematicBreak(for: owner, in: $0, line: $1, lineOrigin: $2)
                },
            ])
        }
    }

    private func processBlockquote(_ children: [MarkdownBlockNode], needsFixAttributes: inout Bool) -> NSAttributedString {
        guard !children.isEmpty else { return NSAttributedString() }
        let style = RenderCaches.paragraphStyle(paragraphSpacing: 8, lineSpacing: 4, firstLineHeadIndent: 16, headIndent: 16)
        let result = NSMutableAttributedString()
        for child in children {
            guard case let .paragraph(content) = child else {
                assertionFailure("Blockquote should only contain paragraphs after flattening")
                continue
            }
            result.append(content.render(theme: theme, context: context, decoration: inlineTextDecoration, needsFixAttributes: &needsFixAttributes))
            if !result.string.hasSuffix("\n") {
                result.append(RenderCaches.newline(font: theme.fonts.body))
            }
        }
        while result.string.hasSuffix("\n") {
            result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1))
        }
        guard result.length > 0 else { return result }
        result.addAttributes([.paragraphStyle: style, .blockquoteGroup: BlockquoteGroup()], range: NSRange(location: 0, length: result.length))
        result.append(NSAttributedString(string: "\n", attributes: [.font: theme.fonts.body, .paragraphStyle: style]))
        return result
    }

    private func processList(_ node: MarkdownBlockNode, needsFixAttributes: inout Bool) -> NSAttributedString {
        let items = node.flattenedListItems()
        let result = NSMutableAttributedString()
        let theme = theme
        result.beginEditing()
        for (index, item) in items.enumerated() {
            let indent = CGFloat(item.depth + 1) * ListMarkerLayout.indent
            let style = RenderCaches.paragraphStyle(
                paragraphSpacing: index != items.count - 1 ? theme.spacings.list : theme.spacings.paragraph,
                lineSpacing: 4,
                firstLineHeadIndent: indent,
                headIndent: indent
            )
            let itemStart = result.length
            if item.showsMarker {
                let mark: MarkLineDrawingAction.Mark = item.ordered ? .numbered(item.index) : item.isTask ? .checkbox(isDone: item.isDone) : .bullet(depth: item.depth)
                let prefix = item.depth == 0 ? "" : String(repeating: "  ", count: item.depth)
                let markerText = prefix + (item.isTask ? (item.isDone ? "- [x] " : "- [ ] ") : item.ordered ? "\(item.index). " : "- ")
                result.append(RenderCaches.listMarker(mark: mark, depth: item.depth, markerText: markerText, theme: theme) {
                    Self.drawMarker(mark, theme: theme, in: $0, line: $1, lineOrigin: $2)
                })
            }
            for inline in item.paragraph {
                result.append(inline.render(theme: theme, context: context, decoration: inlineTextDecoration, needsFixAttributes: &needsFixAttributes))
            }
            result.append(RenderCaches.newline(font: theme.fonts.body))
            result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: itemStart, length: result.length - itemStart))
        }
        result.endEditing()
        return result
    }

    private func processCodeBlock(language: String?, content: String, subviews: inout [UIView]) -> NSAttributedString {
        let trimmed = content.deletingSuffix(of: .whitespacesAndNewlines)
        let codeView = viewProvider.acquireCodeView()
        codeView.theme = theme
        codeView.language = language ?? ""
        codeView.content = trimmed
        subviews.append(codeView)
        return contextViewFragment(for: codeView, representation: NSAttributedString(string: trimmed + "\n"), appearance: .of(codeView))
    }

    private func processTable(columnAlignments: [RawTableColumnAlignment], rows: [RawTableRow], subviews: inout [UIView]) -> NSAttributedString {
        let tableView = viewProvider.acquireTableView()
        let representedText: NSAttributedString
        if let reused = tableView.representedText(reusingRows: rows, columnAlignments: columnAlignments, theme: theme, content: context) {
            representedText = reused
        } else {
            let contents = rows.map { $0.cells.map { $0.content.render(theme: theme, context: context, decoration: inlineTextDecoration) } }
            representedText = NSAttributedString(string: contents.map { $0.map(\.string).joined(separator: "\t") }.joined(separator: "\n") + "\n")
            tableView.setTheme(theme)
            tableView.setContents(contents, columnAlignments: columnAlignments)
            tableView.rememberRenderedSource(rows: rows, columnAlignments: columnAlignments, theme: theme, content: context, representedText: representedText)
        }
        subviews.append(tableView)
        return contextViewFragment(for: tableView, representation: representedText, appearance: .of(tableView))
    }

    private func contextViewFragment(for view: UIView, representation: NSAttributedString, appearance: ContextViewAttachment.Appearance) -> NSAttributedString {
        let style = RenderCaches.paragraphStyle(paragraphSpacing: theme.spacings.paragraph, lineSpacing: 4, minimumLineHeight: appearance.size.height)
        return paragraph(style: style) {
            NSMutableAttributedString(string: TextLabel.Attachment.replacementText, attributes: [
                .font: theme.fonts.body,
                .litextAttachment: ContextViewAttachment(representation: representation, appearance: appearance),
                .contextView: view,
            ])
        }
    }

    private func paragraph(style: NSParagraphStyle, content: () -> NSMutableAttributedString) -> NSMutableAttributedString {
        let string = content()
        if !string.string.hasSuffix("\n") {
            string.append(RenderCaches.newline(font: theme.fonts.body))
        }
        string.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: string.length))
        return string
    }
}

extension String {
    func deletingSuffix(of characterSet: CharacterSet) -> String {
        var result = self
        while let scalar = result.last?.unicodeScalars.first, characterSet.contains(scalar) {
            result.removeLast()
        }
        return result
    }
}
