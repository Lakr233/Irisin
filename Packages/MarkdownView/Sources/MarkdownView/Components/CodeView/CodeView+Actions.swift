//
//  CodeView+Actions.swift
//  MarkdownView
//

import Foundation
import UIKit

extension CodeView {
    /// How long Copy shows a checkmark after it is tapped.
    static let copyFeedbackDuration: TimeInterval = 1.5

    static let copySymbol = TableSymbol.copy
    static let copiedSymbol = TableSymbol.copied
    static let expandSymbol = TableSymbol.expand

    /// The bar's buttons from the trailing edge: Expand, then Copy — Copy,
    /// Expand reading left to right. Download is in the sheet Expand opens.
    var barButtons: [UIButton] {
        [expandButton, copyButton]
    }

    /// Swaps Copy for a checkmark, and back after `copyFeedbackDuration`;
    /// another tap restarts the wait.
    func showCopyFeedback() {
        setCopySymbol(Self.copiedSymbol)
        schedule(#selector(resetCopyFeedback), after: Self.copyFeedbackDuration)
    }

    /// Puts Copy back and drops a pending reset.
    @objc func resetCopyFeedback() {
        cancelScheduled(#selector(resetCopyFeedback))
        setCopySymbol(Self.copySymbol)
    }

    private func setCopySymbol(_ name: String) {
        let image = UIImage(
            systemName: name,
            withConfiguration: UIImage.SymbolConfiguration(scale: .small)
        )
        copyButton.setImage(image, for: .normal)
    }
}
