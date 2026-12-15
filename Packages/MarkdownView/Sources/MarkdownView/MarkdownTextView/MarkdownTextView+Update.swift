//
//  MarkdownTextView+Update.swift
//  MarkdownView
//
//  Created by 秋星桥 on 7/9/25.
//

import CoreText
import Litext

extension MarkdownTextView {
    func updateTextExecute() {
        assert(Thread.isMainThread)

        for view in contextViews {
            view.removeFromSuperview()
        }
        contextViews.removeAll()

        let artifacts = TextBuilder.build(view: self)
        textLabelView.attributedText = artifacts.document
        contextViews = artifacts.subviews

        for view in artifacts.subviews {
            if let view = view as? CodeView {
                view.textView.delegate = self
            }
            if let view = view as? TableView {
                view.textSelectionDelegate = self
            }
        }

        textLabelView.setNeedsLayout()
        setNeedsLayout()

        textLabelView.setNeedsDisplay()
        setNeedsDisplay()
    }
}
