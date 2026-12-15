//
//  InlineNode+Render.swift
//  MarkdownView
//
//  Created by 秋星桥 on 2025/1/3.
//

import Foundation
import Litext
import MarkdownParser
import UIKit

extension [MarkdownInlineNode] {
    @MainActor
    func render(
        theme: MarkdownTheme,
        context: MarkdownContent
    ) -> NSMutableAttributedString {
        let result = NSMutableAttributedString()
        for node in self {
            result.append(node.render(
                theme: theme,
                context: context
            ))
        }
        return result
    }
}

extension MarkdownInlineNode {
    @MainActor
    func render(
        theme: MarkdownTheme,
        context: MarkdownContent
    ) -> NSAttributedString {
        assert(Thread.isMainThread)
        switch self {
        case let .text(string):
            return context.cachedBodyText(string, theme: theme)
        case .softBreak:
            return context.cachedBodyText(" ", theme: theme)
        case .lineBreak:
            return context.cachedBodyText("\n", theme: theme)
        case let .html(string) where InlineCode.isLineBreak(string):
            return NSMutableAttributedString(string: "\n", attributes: [.font: theme.fonts.body])
        case let .code(string), let .html(string):
            return NSMutableAttributedString(attributedString: InlineCode.attributedString(string, theme: theme))
        case let .emphasis(children):
            let ans = NSMutableAttributedString()
            children
                .map { $0.render(theme: theme, context: context) }
                .forEach { ans.append($0) }
            ans.addAttributes(
                [
                    .underlineStyle: NSUnderlineStyle.thick.rawValue,
                    .underlineColor: theme.colors.emphasis,
                ],
                range: NSRange(location: 0, length: ans.length)
            )
            return ans
        case let .strong(children):
            let ans = NSMutableAttributedString()
            children
                .map { $0.render(theme: theme, context: context) }
                .forEach { ans.append($0) }
            ans.enumerateAttribute(.font, in: NSRange(location: 0, length: ans.length)) { value, range, _ in
                guard let font = value as? UIFont, font != theme.fonts.body else {
                    ans.addAttribute(.font, value: theme.fonts.bold, range: range)
                    return
                }
                let traits = font.fontDescriptor.symbolicTraits.union(.traitBold)
                let boldFont = font.fontDescriptor.withSymbolicTraits(traits)
                    .map { UIFont(descriptor: $0, size: 0) } ?? font
                ans.addAttribute(.font, value: boldFont, range: range)
            }
            return ans
        case let .strikethrough(children):
            let ans = NSMutableAttributedString()
            children
                .map { $0.render(theme: theme, context: context) }
                .forEach { ans.append($0) }
            ans.addAttributes(
                [.strikethroughStyle: NSUnderlineStyle.thick.rawValue],
                range: NSRange(location: 0, length: ans.length)
            )
            return ans
        case let .link(destination, children):
            let ans = NSMutableAttributedString()
            children
                .map { $0.render(theme: theme, context: context) }
                .forEach { ans.append($0) }
            ans.addAttributes(
                [
                    .link: destination,
                    .foregroundColor: theme.colors.highlight,
                ],
                range: NSRange(location: 0, length: ans.length)
            )
            return ans
        case let .image(source, _): // children => alternative text can be ignored?
            return NSAttributedString(
                string: source,
                attributes: [
                    .link: source,
                    .font: theme.fonts.body,
                    .foregroundColor: theme.colors.body,
                ]
            )
        }
    }
}
