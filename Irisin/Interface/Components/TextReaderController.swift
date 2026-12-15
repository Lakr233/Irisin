//
//  TextReaderController.swift
//  Irisin
//
//  Created by Lakr Aream on 2026/9/17.
//  Copyright © 2026 Lakr Aream. All rights reserved.
//

import SnapKit
import UIKit

/// Read-only code and text viewer with a pinned line-number gutter, optional
/// line wrapping, shell syntax highlighting, and Share.
final class TextReaderController: UIViewController, UITextViewDelegate {
    nonisolated enum Language: Equatable, Sendable {
        case shell
    }

    private static let lineHeightMultiple: CGFloat = 1.2
    private static let unwrappedContainerWidth: CGFloat = 10_000_000

    private let text: String
    private let language: Language?
    private let lineStarts: [Int]

    let textView: UITextView
    let gutterView = LineNumberGutterView()

    private(set) var isLineWrappingEnabled = false
    private var gutterWidthConstraint: Constraint?
    private var lastLayoutWidth: CGFloat = 0
    private var lastSafeAreaLeft: CGFloat = 0

    private lazy var shareItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            primaryAction: UIAction { [weak self] _ in
                self?.share()
            }
        )
        item.accessibilityLabel = String(localized: "Share")
        return item
    }()

    private lazy var wrapItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "arrow.turn.down.left"),
            primaryAction: UIAction { [weak self] _ in
                self?.toggleLineWrapping()
            }
        )
        item.accessibilityLabel = String(localized: "Wrap Lines")
        item.isSelected = false
        return item
    }()

    init(title: String, text: String, language: Language? = nil) {
        self.text = text
        self.language = language
        lineStarts = Self.lineStarts(in: text)
        if #available(iOS 16.0, *) {
            textView = UITextView(usingTextLayoutManager: false)
        } else {
            textView = UITextView()
        }
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItems = [shareItem, wrapItem]

        view.backgroundColor = .codeBackground

        gutterView.isAccessibilityElement = false
        gutterView.accessibilityElementsHidden = true
        gutterView.textView = textView
        gutterView.lineStarts = lineStarts
        gutterView.lineHeightMultiple = Self.lineHeightMultiple
        gutterView.font = UIFont.monospaced(.footnote).monospacedDigitFont

        textView.isEditable = false
        textView.isSelectable = true
        textView.alwaysBounceVertical = true
        textView.spellCheckingType = .no
        textView.autocorrectionType = .no
        textView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        textView.textContainer.lineFragmentPadding = 0
        textView.backgroundColor = .codeBackground
        textView.delegate = self

        view.addSubview(gutterView)
        view.addSubview(textView)

        gutterView.snp.makeConstraints { make in
            make.top.bottom.leading.equalToSuperview()
            gutterWidthConstraint = make.width.equalTo(gutterWidth()).constraint
        }
        textView.snp.makeConstraints { make in
            make.top.bottom.trailing.equalToSuperview()
            make.leading.equalTo(gutterView.snp.trailing)
        }

        applyText(preservingViewport: false)
        applyWrapping()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = textView.bounds.width
        if width > 0, width != lastLayoutWidth {
            lastLayoutWidth = width
            applyWrapping()
        }
        gutterView.setNeedsDisplay()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        let left = view.safeAreaInsets.left
        if left != lastSafeAreaLeft {
            lastSafeAreaLeft = left
            gutterView.leadingSafeInset = left
            gutterWidthConstraint?.update(offset: gutterWidth())
            gutterView.setNeedsDisplay()
        }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        guard previous?.userInterfaceStyle != traitCollection.userInterfaceStyle
            || previous?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
        else { return }

        gutterView.font = UIFont.monospaced(.footnote).monospacedDigitFont
        gutterWidthConstraint?.update(offset: gutterWidth())
        applyText(preservingViewport: true)
        applyWrapping()
        gutterView.setNeedsDisplay()
    }

    func toggleLineWrapping() {
        isLineWrappingEnabled.toggle()
        wrapItem.isSelected = isLineWrappingEnabled
        applyWrapping()
    }

    // MARK: - UITextViewDelegate / UIScrollViewDelegate

    func scrollViewDidScroll(_: UIScrollView) {
        gutterView.setNeedsDisplay()
    }

    func textViewDidChangeSelection(_: UITextView) {
        gutterView.setNeedsDisplay()
    }

    // MARK: - Line Counting

    /// UTF-16 start offset of every logical line in `text`. An empty string
    /// has one line at offset 0, and a trailing newline opens one more line.
    nonisolated static func lineStarts(in text: String) -> [Int] {
        let units = Array(text.utf16)
        let count = units.count
        var starts = [0]
        var index = 0
        while index < count {
            let unit = units[index]
            if unit == 0x0A {
                starts.append(index + 1)
                index += 1
            } else if unit == 0x0D {
                if index + 1 < count, units[index + 1] == 0x0A {
                    starts.append(index + 2)
                    index += 2
                } else {
                    starts.append(index + 1)
                    index += 1
                }
            } else {
                index += 1
            }
        }
        return starts
    }

    // MARK: - Private

    private func applyText(preservingViewport: Bool) {
        let savedSelection = textView.selectedRange
        let savedOffset = textView.contentOffset

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineHeightMultiple = Self.lineHeightMultiple

        let font = UIFont.monospaced(.footnote)
        let emphasizedFont = UIFont.monospaced(.footnote, emphasized: true)
        textView.attributedText = ShellSyntaxHighlighter.attributedString(
            for: text,
            highlighted: language == .shell,
            font: font,
            emphasizedFont: emphasizedFont,
            paragraphStyle: paragraphStyle
        )

        if preservingViewport {
            let length = textView.textStorage.length
            let clampedLocation = min(savedSelection.location, length)
            let clampedLength = min(savedSelection.length, length - clampedLocation)
            textView.selectedRange = NSRange(location: clampedLocation, length: clampedLength)
            textView.contentOffset = savedOffset
        }
    }

    private func applyWrapping() {
        let horizontalInsets = textView.textContainerInset.left + textView.textContainerInset.right
        let availableWidth = max(textView.bounds.width - horizontalInsets, 1)
        let fullRange = NSRange(location: 0, length: textView.textStorage.length)

        if isLineWrappingEnabled {
            textView.textContainer.widthTracksTextView = true
            textView.textContainer.lineBreakMode = .byWordWrapping
            textView.showsHorizontalScrollIndicator = false
            textView.alwaysBounceHorizontal = false
            if textView.bounds.width > 0 {
                textView.textContainer.size = CGSize(
                    width: availableWidth,
                    height: CGFloat.greatestFiniteMagnitude
                )
            }
            textView.layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
            if textView.contentOffset.x > -textView.adjustedContentInset.left {
                textView.contentOffset.x = -textView.adjustedContentInset.left
            }
        } else {
            textView.textContainer.widthTracksTextView = false
            textView.textContainer.lineBreakMode = .byClipping
            textView.showsHorizontalScrollIndicator = true
            textView.alwaysBounceHorizontal = false
            textView.textContainer.size = CGSize(
                width: Self.unwrappedContainerWidth,
                height: CGFloat.greatestFiniteMagnitude
            )
            textView.layoutManager.invalidateLayout(forCharacterRange: fullRange, actualCharacterRange: nil)
            textView.layoutManager.ensureLayout(for: textView.textContainer)
            let usedWidth = ceil(textView.layoutManager.usedRect(for: textView.textContainer).width)
            textView.textContainer.size = CGSize(
                width: max(availableWidth, usedWidth),
                height: CGFloat.greatestFiniteMagnitude
            )
        }

        textView.setNeedsLayout()
        gutterView.setNeedsDisplay()
    }

    private func gutterWidth() -> CGFloat {
        let digits = max(String(lineStarts.count).count, 1)
        let sample = String(repeating: "8", count: digits) as NSString
        let font = UIFont.monospaced(.footnote).monospacedDigitFont
        let digitsWidth = ceil(sample.size(withAttributes: [.font: font]).width)
        return lastSafeAreaLeft + 8 + digitsWidth + 8
    }

    private func share() {
        ShareSheet.present([text], anchor: PopoverAnchor(shareItem), from: self)
    }
}

/// Pinned sibling gutter that draws logical line numbers aligned with
/// TextKit 1's line fragments. Soft-wrapped continuation fragments carry no
/// number.
final class LineNumberGutterView: UIView {
    weak var textView: UITextView?
    var lineStarts: [Int] = [0]
    var font: UIFont = .monospaced(.footnote).monospacedDigitFont
    var lineHeightMultiple: CGFloat = 1.2
    var leadingSafeInset: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = true
        contentMode = .redraw
        backgroundColor = .codeGutterBackground
        isAccessibilityElement = false
        accessibilityElementsHidden = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    override func draw(_: CGRect) {
        UIColor.codeGutterBackground.setFill()
        UIRectFill(bounds)

        let hairlineWidth = 1 / max(traitCollection.displayScale, 1)
        UIColor.codeGutterHairline.setFill()
        UIRectFill(
            CGRect(
                x: bounds.maxX - hairlineWidth,
                y: bounds.minY,
                width: hairlineWidth,
                height: bounds.height
            )
        )

        guard let textView, !lineStarts.isEmpty else { return }

        let inset = textView.textContainerInset
        let containerMinY = max(0, textView.bounds.minY - inset.top)
        let containerMaxY = max(containerMinY, textView.bounds.maxY - inset.top)
        let visibleContainerRect = CGRect(
            x: 0,
            y: containerMinY,
            width: max(textView.textContainer.size.width, 1),
            height: max(containerMaxY - containerMinY, 1)
        )

        let layoutManager = textView.layoutManager
        let visibleGlyphRange = layoutManager.glyphRange(
            forBoundingRect: visibleContainerRect,
            in: textView.textContainer
        )

        let selectedLineIndex: Int? = if textView.isFirstResponder || textView.selectedRange.length > 0 {
            lineIndex(containingUTF16Offset: textView.selectedRange.location)
        } else {
            nil
        }

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.alignment = .right
        paragraphStyle.lineHeightMultiple = lineHeightMultiple

        let drawLineNumber: (Int, CGRect) -> Void = { lineIndex, fragmentRect in
            let y = self.convert(CGPoint(x: 0, y: fragmentRect.minY + inset.top), from: textView).y
            guard y + fragmentRect.height >= self.bounds.minY, y <= self.bounds.maxY else { return }

            let isSelected = selectedLineIndex == lineIndex
            if isSelected {
                UIColor.codeSelectedLineBackground.setFill()
                UIRectFill(
                    CGRect(
                        x: self.bounds.minX,
                        y: y,
                        width: max(self.bounds.width - hairlineWidth, 0),
                        height: fragmentRect.height
                    )
                )
            }

            let attributes: [NSAttributedString.Key: Any] = [
                .font: self.font,
                .foregroundColor: isSelected ? UIColor.codeSelectedLineNumber : UIColor.codeLineNumber,
                .paragraphStyle: paragraphStyle,
            ]
            let number = "\(lineIndex + 1)" as NSString
            let textRect = CGRect(
                x: self.leadingSafeInset + 8,
                y: y,
                width: max(self.bounds.width - self.leadingSafeInset - 16 - hairlineWidth, 0),
                height: fragmentRect.height
            )
            number.draw(in: textRect, withAttributes: attributes)
        }

        if visibleGlyphRange.length > 0 {
            layoutManager.enumerateLineFragments(forGlyphRange: visibleGlyphRange) { rect, _, _, glyphRange, _ in
                let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
                guard let lineIndex = self.exactLineIndex(startingAtUTF16Offset: charRange.location) else {
                    return
                }
                drawLineNumber(lineIndex, rect)
            }
        }

        let extraRect = layoutManager.extraLineFragmentRect
        if !extraRect.isEmpty {
            drawLineNumber(lineStarts.count - 1, extraRect)
        }
    }

    private func exactLineIndex(startingAtUTF16Offset offset: Int) -> Int? {
        var low = 0
        var high = lineStarts.count - 1
        while low <= high {
            let mid = low + (high - low) / 2
            let value = lineStarts[mid]
            if value == offset {
                return mid
            }
            if value < offset {
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return nil
    }

    private func lineIndex(containingUTF16Offset offset: Int) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = low + (high - low + 1) / 2
            if lineStarts[mid] <= offset {
                low = mid
            } else {
                high = mid - 1
            }
        }
        return low
    }
}
