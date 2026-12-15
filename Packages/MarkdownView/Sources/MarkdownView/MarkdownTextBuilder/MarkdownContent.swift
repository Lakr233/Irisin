import Foundation
import LRUCache
import MarkdownParser

/// Parsed and pre-rendered markdown ready for display in ``MarkdownTextView``.
public final class MarkdownContent: @unchecked Sendable {
    private struct InlineRenderCacheKey: Hashable, @unchecked Sendable {
        let text: String
        let localeIdentifier: String
        let font: UIFont
        let color: UIColor
    }

    @MainActor private static let inlineRenderCache = LRUCache<InlineRenderCacheKey, NSAttributedString>(countLimit: 4096)
    private static let perContentCacheLimit = 4

    @MainActor
    struct CachedDocumentRender {
        let document: NSAttributedString
        let fragmentCache: BlockFragmentCache
        let hasBlockquotes: Bool
    }

    @MainActor
    enum CachedRender {
        case document(CachedDocumentRender)
        case pureBlocks([NSAttributedString?])
    }

    /// Main-actor-only box so nonisolated `init(blocks:locale:)` pays zero allocation cost.
    private final class RenderCacheStorage {
        var entries: [(theme: MarkdownTheme, decorationKey: AnyHashable, entry: CachedRender)] = []
    }

    private var renderCacheStorage: RenderCacheStorage?

    public let blocks: [MarkdownBlockNode]
    public let locale: Locale

    public init(
        blocks: [MarkdownBlockNode],
        locale: Locale = .autoupdatingCurrent
    ) {
        self.blocks = blocks
        self.locale = locale
    }

    @MainActor
    public init(parserResult: MarkdownParser.ParseResult, theme _: MarkdownTheme = .default, locale: Locale = .autoupdatingCurrent) {
        blocks = parserResult.document
        self.locale = locale
    }

    @MainActor
    public convenience init(markdown: String, theme: MarkdownTheme = .default, locale: Locale = .autoupdatingCurrent) {
        self.init(parserResult: MarkdownParser().parse(markdown), theme: theme, locale: locale)
    }

    public init() {
        blocks = []
        locale = .autoupdatingCurrent
    }

    @MainActor
    func cachedBodyText(_ text: String, theme: MarkdownTheme) -> NSAttributedString {
        let key = InlineRenderCacheKey(text: text, localeIdentifier: locale.identifier, font: theme.fonts.body, color: theme.colors.body)
        return Self.inlineRenderCache.getOrSet(key) {
            let rendered = NSMutableAttributedString(string: text, attributes: [.font: theme.fonts.body, .foregroundColor: theme.colors.body])
            MarkdownContentLocale.resolveFonts(in: rendered, fallbackLocale: locale)
            return rendered.copy() as! NSAttributedString
        }
    }

    @MainActor
    func cachedRender(theme: MarkdownTheme, decorationKey: AnyHashable) -> CachedRender? {
        renderCacheStorage?.entries.first { $0.theme == theme && $0.decorationKey == decorationKey }?.entry
    }

    @MainActor
    func cachedDocumentRender(theme: MarkdownTheme, decorationKey: AnyHashable) -> CachedDocumentRender? {
        guard case let .document(render) = cachedRender(theme: theme, decorationKey: decorationKey) else { return nil }
        return render
    }

    @MainActor
    func cachedPureBlock(at index: Int, theme: MarkdownTheme, decorationKey: AnyHashable) -> NSAttributedString? {
        guard case let .pureBlocks(fragments) = cachedRender(theme: theme, decorationKey: decorationKey), fragments.indices.contains(index) else { return nil }
        return fragments[index]
    }

    @MainActor
    func storeRender(_ entry: CachedRender, theme: MarkdownTheme, decorationKey: AnyHashable) {
        let storage = renderCacheStorage ?? {
            let created = RenderCacheStorage()
            renderCacheStorage = created
            return created
        }()
        if let index = storage.entries.firstIndex(where: { $0.theme == theme && $0.decorationKey == decorationKey }) {
            storage.entries[index].entry = entry
            return
        }
        if storage.entries.count >= Self.perContentCacheLimit {
            storage.entries.removeFirst()
        }
        storage.entries.append((theme, decorationKey, entry))
    }

    @MainActor
    func invalidateRenderCache() {
        renderCacheStorage = nil
    }

    @MainActor
    public func prewarm(theme: MarkdownTheme = .default) {
        guard !blocks.isEmpty else { return }
        let key = MarkdownTextView.defaultInlineDecorationCacheKey
        guard cachedRender(theme: theme, decorationKey: key) == nil else { return }
        TextBuilder.prewarm(content: self, theme: theme, decorationKey: key)
    }
}
