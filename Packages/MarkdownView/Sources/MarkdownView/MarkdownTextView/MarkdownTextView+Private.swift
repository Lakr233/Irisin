//
//  MarkdownTextView+Private.swift
//  MarkdownView
//
//  Created by 秋星桥 on 7/9/25.
//

import Foundation
import Litext

extension MarkdownTextView {
    /// Hands the current link handler to the table views already on screen;
    /// layout does the same for views placed later.
    func syncContextViewHandlers() {
        for case let tableView as TableView in contextViews {
            tableView.linkHandler = linkHandler
        }
    }

    /// Rebuilds the document for `content`.
    func use(_ content: MarkdownContent) {
        assert(Thread.isMainThread)
        self.content = content
        autoreleasepool { updateTextExecute() }
        invalidateIntrinsicContentSize()
        layoutIfNeeded()
    }
}
