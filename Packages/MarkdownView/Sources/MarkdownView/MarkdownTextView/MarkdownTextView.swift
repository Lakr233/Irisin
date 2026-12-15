//
//  Created by ktiays on 2025/1/20.
//  Copyright (c) 2025 ktiays. All rights reserved.
//

import CoreText
import Litext
import MarkdownParser

open class MarkdownTextView: UIView, TextLabelViewDelegate {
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
            themeStorage = newValue
            textLabelView.selectionBackgroundColor = newValue.colors.selectionBackground
            use(content)
        }
    }

    var contextViews: [UIView] = []
    var blockquoteBars: [BlockquoteBarView] = []
    /// Where each placed code or table view's attachment sits in the text,
    /// so a selection can tell which of them it covers.
    var contextViewLocations: [ObjectIdentifier: Int] = [:]

    /// - Parameter textLabelView: the label that draws the document body.
    ///   Pass a `TextLabelView` subclass to change how body text is drawn
    ///   while code blocks, tables and selection keep working as before.
    public init(textLabelView: TextLabelView = MarkdownTextLabelView()) {
        self.textLabelView = textLabelView
        super.init(frame: .zero)
        if textLabelView.lineRenderer == nil {
            textLabelView.lineRenderer = InlineCodeLineRenderer()
        }
        textLabelView.isSelectable = true
        textLabelView.selectionBackgroundColor = theme.colors.selectionBackground
        textLabelView.delegate = self
        textLabelView.backgroundColor = .clear
        // The label is sized in layout rather than by constraints: its height
        // decides how much text CoreText lays out, and a frame that trails
        // the view by one pass drops the tail of the document.
        addSubview(textLabelView)
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override open func layoutSubviews() {
        super.layoutSubviews()
        textLabelView.frame = bounds
        textLabelView.preferredMaxLayoutWidth = bounds.width
        // The placement below reads the label's layout, so the label has
        // to be laid out first. iOS 18 can clear the label's pending
        // layout before this runs and lay it out only afterwards, which
        // leaves `layoutIfNeeded()` with nothing to do and the label with
        // no lines: every code block and table would be hidden, and stay
        // hidden until the frame next changes.
        textLabelView.setNeedsLayout()
        textLabelView.layoutIfNeeded()
        syncContextViewLayout()
    }

    override open var intrinsicContentSize: CGSize {
        textLabelView.intrinsicContentSize
    }

    open func boundingSize(for width: CGFloat) -> CGSize {
        textLabelView.preferredMaxLayoutWidth = width
        return textLabelView.intrinsicContentSize
    }

    /// Replaces the displayed content immediately.
    open func setContentImmediately(_ content: MarkdownContent) {
        assert(Thread.isMainThread)
        use(content)
    }

    /// Parses and displays markdown text in one step.
    open func setMarkdown(_ markdown: String) {
        setContentImmediately(.init(markdown: markdown, theme: theme))
    }

    // MARK: - TextLabelViewDelegate

    // Declared here rather than in an extension so a subclass can override
    // them. Overrides must call `super`.

    open func textLabelView(_ label: TextLabelView, didChangeSelection _: NSRange?) {
        // Code and table views report their own labels here too; only the
        // document's selection can run across them.
        guard label === textLabelView else { return }
        syncContextViewSelection()
    }

    open func textLabelView(_: TextLabelView, didDragSelectionAt _: CGPoint) {}

    open func textLabelView(_: TextLabelView, didTapHighlightRegion highlightRegion: TextLabel.HighlightRegion, at location: CGPoint) {
        let link = highlightRegion.attributes[NSAttributedString.Key.link]
        let range = highlightRegion.stringRange
        if let url = link as? URL {
            linkHandler?(.url(url), range, location)
        } else if let string = link as? String {
            linkHandler?(.string(string), range, location)
        }
    }

    /// Returns `nil`, the system's menu.
    open func textLabelView(
        _: TextLabelView,
        editMenuForSelection _: NSRange,
        suggestedActions _: [UIMenuElement]
    ) -> UIMenu? {
        nil
    }
}
