import Foundation
import Litext
import QuartzCore

extension MarkdownTextView {
    var usesDefaultInlineDecoration: Bool {
        type(of: self) == MarkdownTextView.self
    }

    var effectiveInlineDecorationCacheKey: AnyHashable? {
        inlineDecorationCacheKey ?? (usesDefaultInlineDecoration ? Self.defaultInlineDecorationCacheKey : nil)
    }

    func enqueueStreamedContent(_ content: MarkdownContent) {
        guard let interval = throttleInterval, interval > 0 else {
            contentScheduler.cancel()
            deliverStreamedContent(content)
            return
        }
        contentScheduler.schedule(content) { [weak self] value in
            guard let self else { return 0 }
            let start = CACurrentMediaTime()
            deliverStreamedContent(value)
            guard let interval = throttleInterval, interval > 0 else { return 0 }
            return start + interval
        }
    }

    func cancelPendingStreamedContent() {
        contentScheduler.cancel()
    }

    func resubscribeKeepingPendingContent() {
        guard let pending = contentScheduler.cancel(), pending !== content else { return }
        use(pending)
    }

    func use(_ content: MarkdownContent, resizes: Bool = true, streamed: Bool = false) {
        assert(Thread.isMainThread)
        rebuildIsStreamed = streamed
        defer { rebuildIsStreamed = false }
        self.content = content
        autoreleasepool { updateTextExecute() }
        if resizes {
            invalidateIntrinsicContentSize()
        }
        guard !defersLayoutDuringContentUpdate, bounds.width > 0, bounds.height > 0, !contextViews.isEmpty else { return }
        layoutIfNeeded()
    }

    func updateTextExecute() {
        assert(Thread.isMainThread)
        if content.blocks.isEmpty {
            applyPureDocument(Self.emptyAttributedString, fragmentCache: .init(), hasBlockquotes: false)
            return
        }
        if let decorationKey = effectiveInlineDecorationCacheKey,
           let cached = content.cachedDocumentRender(theme: theme, decorationKey: decorationKey)
        {
            applyPureDocument(cached.document, fragmentCache: cached.fragmentCache, hasBlockquotes: cached.hasBlockquotes)
            return
        }

        let oldViews = Set(contextViews)
        let ownedContextViews: [UIView]
        if !contextViews.isEmpty {
            for view in contextViews {
                viewProvider.stash(view)
            }
            viewProvider.reorderViews(matching: contextViews)
            ownedContextViews = contextViews
            contextViews.removeAll(keepingCapacity: true)
        } else {
            ownedContextViews = []
        }

        let artifacts = TextBuilder.build(view: self, viewProvider: viewProvider, ownedContextViews: ownedContextViews)
        contextViews = artifacts.subviews
        let newContextViews = artifacts.subviews.isEmpty ? [] : artifacts.subviews.filter { !oldViews.contains($0) }
        applyDocument(artifacts.document, newContextViews: newContextViews, animated: rebuildIsStreamed)
        documentHasBlockquotes = artifacts.hasBlockquotes
        if !documentHasBlockquotes {
            removeAllBlockquoteBars()
        }
        blockFragmentCache = artifacts.fragmentCache

        for view in artifacts.subviews {
            configureContextView(view)
        }
        if artifacts.subviews.isEmpty, !contextViewLocations.isEmpty {
            contextViewLocations.removeAll(keepingCapacity: true)
        }
        if !oldViews.isEmpty {
            for goneView in oldViews.subtracting(artifacts.subviews) {
                goneView.removeFromSuperview()
            }
        }
        markLayoutAndDisplayDirty()
    }

    func removeAllBlockquoteBars() {
        guard !blockquoteBars.isEmpty else { return }
        for bar in blockquoteBars {
            bar.removeFromSuperview()
        }
        blockquoteBars.removeAll(keepingCapacity: true)
    }

    private func applyPureDocument(_ document: NSAttributedString, fragmentCache: BlockFragmentCache, hasBlockquotes: Bool) {
        releaseAllContextViews()
        if !hasBlockquotes {
            removeAllBlockquoteBars()
        }
        documentHasBlockquotes = hasBlockquotes
        blockFragmentCache = fragmentCache
        applyDocument(document, newContextViews: [], animated: rebuildIsStreamed)
        markLayoutAndDisplayDirty()
    }

    private func releaseAllContextViews() {
        guard !contextViews.isEmpty else { return }
        for view in contextViews {
            viewProvider.stash(view)
            view.removeFromSuperview()
        }
        contextViews.removeAll(keepingCapacity: true)
        contextViewLocations.removeAll(keepingCapacity: true)
    }

    private func markLayoutAndDisplayDirty() {
        textLabelView.setNeedsLayout()
        setNeedsLayout()
        textLabelView.setNeedsDisplay()
        setNeedsDisplay()
    }
}
