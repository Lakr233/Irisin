import CoreText
import Litext
import MarkdownParser
import QuartzCore

open class MarkdownTextView: UIView {
    private enum DefaultInlineDecorationKey: Hashable { case identity }

    static let defaultInlineDecorationCacheKey = AnyHashable(DefaultInlineDecorationKey.identity)
    static let emptyAttributedString = NSAttributedString()

    open var linkHandler: ((LinkPayload, NSRange, CGPoint) -> Void)? {
        didSet { syncContextViewHandlers() }
    }

    public internal(set) var content: MarkdownContent = .init()
    public let textLabelView: TextLabelView

    var themeStorage: MarkdownTheme = .default
    open var theme: MarkdownTheme {
        get { themeStorage }
        set {
            guard themeStorage != newValue else { return }
            applyWithoutRebuilding(theme: newValue)
            use(content)
        }
    }

    open weak var trackedScrollView: UIScrollView?
    open var defersLayoutDuringContentUpdate: Bool = false
    open var inlineDecorationCacheKey: AnyHashable? {
        nil
    }

    var contextViews: [UIView] = []
    var blockquoteBars: [BlockquoteBarView] = []
    var documentHasBlockquotes = false
    var contextViewLocations: [ObjectIdentifier: Int] = [:]
    var blockFragmentCache: BlockFragmentCache = .init()
    let contentScheduler = CoalescingScheduler<MarkdownContent>()

    open var throttleInterval: TimeInterval? = 1 / 20 {
        didSet { resubscribeKeepingPendingContent() }
    }

    let viewProvider: ReusableViewProvider
    var rebuildIsStreamed = false

    public init(textLabelView: TextLabelView = MarkdownTextLabelView(), viewProvider: ReusableViewProvider = .init()) {
        self.textLabelView = textLabelView
        self.viewProvider = viewProvider
        super.init(frame: .zero)
        if textLabelView.lineRenderer == nil {
            textLabelView.lineRenderer = InlineCodeLineRenderer()
        }
        textLabelView.isSelectable = true
        textLabelView.selectionBackgroundColor = theme.colors.selectionBackground
        textLabelView.delegate = self
        textLabelView.backgroundColor = .clear
        addSubview(textLabelView)
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func layoutContent() {
        textLabelView.frame = bounds
        textLabelView.preferredMaxLayoutWidth = bounds.width
        // iOS 18 can clear pending layout before layoutSubviews, hiding context views if skipped.
        textLabelView.setNeedsLayout()
        textLabelView.layoutIfNeeded()
        if !contextViews.isEmpty || documentHasBlockquotes || !blockquoteBars.isEmpty {
            syncContextViewLayout()
        }
    }

    override open func layoutSubviews() {
        super.layoutSubviews()
        layoutContent()
    }

    override open var intrinsicContentSize: CGSize {
        textLabelView.intrinsicContentSize
    }

    open func boundingSize(for width: CGFloat) -> CGSize {
        textLabelView.preferredMaxLayoutWidth = width
        return textLabelView.intrinsicContentSize
    }

    open func decorate(inlineText text: NSAttributedString, theme _: MarkdownTheme) -> NSAttributedString {
        text
    }

    open func invalidateInlineDecoration() {
        assert(Thread.isMainThread)
        blockFragmentCache = .init()
        content.invalidateRenderCache()
        for case let tableView as TableView in contextViews {
            tableView.forgetRenderedSource()
        }
        use(content)
    }

    open func setContentImmediately(_ content: MarkdownContent) {
        assert(Thread.isMainThread)
        cancelPendingStreamedContent()
        use(content)
    }

    open func setContentImmediately(_ content: MarkdownContent, theme: MarkdownTheme) {
        applyWithoutRebuilding(theme: theme)
        setContentImmediately(content)
    }

    func applyWithoutRebuilding(theme: MarkdownTheme) {
        guard themeStorage != theme else { return }
        themeStorage = theme
        textLabelView.selectionBackgroundColor = theme.colors.selectionBackground
    }

    open func setContent(_ content: MarkdownContent) {
        assert(Thread.isMainThread)
        enqueueStreamedContent(content)
    }

    func deliverStreamedContent(_ content: MarkdownContent) {
        use(content, streamed: true)
    }

    open func setMarkdown(_ markdown: String) {
        setContentImmediately(.init(markdown: markdown, theme: theme))
    }

    open func reset() {
        assert(Thread.isMainThread)
        cancelPendingStreamedContent()
        use(.init())
    }

    open func applyDocument(_ document: NSAttributedString, newContextViews _: [UIView], animated _: Bool) {
        textLabelView.attributedText = document
    }

    // MARK: - TextLabelViewDelegate

    /// Declared in the class body so external subclasses can override them.
    open func textLabelView(_ label: TextLabelView, didChangeSelection _: NSRange?) {
        guard label === textLabelView else { return }
        syncContextViewSelection()
    }

    open func textLabelView(_ label: TextLabelView, didDragSelectionAt location: CGPoint) {
        guard let scrollView = trackedScrollView else { return }
        autoScroll(scrollView, toFollowDragAt: location, in: label)
    }

    open func textLabelView(_: TextLabelView, didTapHighlightRegion highlightRegion: TextLabel.HighlightRegion, at location: CGPoint) {
        let link = highlightRegion.attributes[.link]
        let range = highlightRegion.stringRange
        if let url = link as? URL {
            linkHandler?(.url(url), range, location)
        } else if let string = link as? String {
            linkHandler?(.string(string), range, location)
        }
    }

    open func textLabelView(_: TextLabelView, editMenuForSelection _: NSRange, suggestedActions _: [UIMenuElement]) -> UIMenu? {
        nil
    }
}

extension MarkdownTextView: TextLabelViewDelegate {}
