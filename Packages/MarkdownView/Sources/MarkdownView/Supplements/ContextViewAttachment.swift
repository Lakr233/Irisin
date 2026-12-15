//
//  ContextViewAttachment.swift
//  MarkdownView
//

import Foundation
import Litext

/// The attachment a code block or a table stands on in the document,
/// carrying its plain-text copy representation.
final class ContextViewAttachment: TextLabel.Attachment {
    private let representation: NSAttributedString

    init(representation: NSAttributedString) {
        self.representation = representation.copy() as! NSAttributedString
        super.init()
    }

    override func attributedStringRepresentation() -> NSAttributedString {
        representation
    }
}
