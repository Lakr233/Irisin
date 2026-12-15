import LRUCache

extension NSAttributedString.Key {
    static let inlineCodeBackground = NSAttributedString.Key("MarkdownView.inlineCodeBackground")
}

/// Inline code rendered as a rounded pill with shared empty-copy spacers.
@MainActor
enum InlineCode {
    nonisolated static let horizontalInset: CGFloat = 4, wrappedEndInset: CGFloat = 2
    nonisolated static let verticalInset: CGFloat = 1, cornerRadius: CGFloat = 5

    nonisolated static func isLineBreak(_ html: String) -> Bool {
        let tag = html.lowercased().filter { !$0.isWhitespace }
        return tag == "<br>" || tag == "<br/>"
    }

    nonisolated static func horizontalExtent(of run: CTRun) -> (CGFloat, CGFloat)? {
        let count = CTRunGetGlyphCount(run)
        guard count > 0 else { return nil }
        var first = CGPoint.zero, last = CGPoint.zero
        CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
        CTRunGetPositions(run, CFRange(location: count - 1, length: 1), &last)
        let width = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil))
        let start = min(first.x, last.x)
        return (start, start + width)
    }

    static func attributedString(_ string: String, theme: MarkdownTheme) -> NSAttributedString {
        let font = theme.fonts.codeInline, codeColor = theme.colors.code, bgColor = theme.colors.codeBackground
        return renderedCache.getOrSet(RenderedCodeKey(string: string, font: font, color: codeColor, backgroundColor: bgColor)) {
            let (background, spacer) = backgroundAndSpacer(color: bgColor, font: font)
            let result = NSMutableAttributedString()
            result.append(spacer)
            result.append(NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: codeColor, .inlineCodeBackground: background]))
            result.append(spacer)
            if !string.utf8.allSatisfy({ $0 < 0x80 }) {
                result.fixAttributes(in: NSRange(location: 0, length: result.length))
            }
            return result.copy() as! NSAttributedString
        }
    }

    /// Shared empty-copy spacer paired with its background so run-delegate identity matches on rebuild.
    private static func backgroundAndSpacer(color: UIColor, font: UIFont) -> (InlineCodeBackground, NSAttributedString) {
        spacers.getOrSet(SpacerKey(color: color, font: font)) {
            let background = InlineCodeBackground(color: color, ascent: font.ascender, descent: abs(font.descender))
            let attachment = TextLabel.Attachment.hold(attrString: NSAttributedString(), size: CGSize(width: horizontalInset, height: 0))
            let spacer = NSMutableAttributedString(attributedString: attachment.attributedString(attributes: [.font: font, .inlineCodeBackground: background]))
            spacer.fixAttributes(in: NSRange(location: 0, length: spacer.length))
            return (background, spacer.copy() as! NSAttributedString)
        }
    }

    private struct SpacerKey: Hashable, @unchecked Sendable { let color: UIColor; let font: UIFont }
    private struct RenderedCodeKey: Hashable, @unchecked Sendable { let string: String; let font: UIFont; let color: UIColor; let backgroundColor: UIColor }
    private static let spacers = LRUCache<SpacerKey, (InlineCodeBackground, NSAttributedString)>(countLimit: 64)
    private static let renderedCache = LRUCache<RenderedCodeKey, NSAttributedString>(countLimit: 1024)
}

/// Pill styling for inline code; uses NSObject `-isEqual:`/`-hash` rather than Swift `Equatable` (FlowDown #452).
final class InlineCodeBackground: NSObject {
    let color: UIColor
    let ascent: CGFloat
    let descent: CGFloat

    init(color: UIColor, ascent: CGFloat, descent: CGFloat) {
        self.color = color
        self.ascent = ascent
        self.descent = descent
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? InlineCodeBackground else { return false }
        return color.isEqual(other.color) && ascent == other.ascent && descent == other.descent
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(color)
        hasher.combine(ascent)
        hasher.combine(descent)
        return hasher.finalize()
    }
}

open class MarkdownTextLabelView: TextLabelView {
    override public init(frame: CGRect) {
        super.init(frame: frame)
        lineRenderer = InlineCodeLineRenderer()
    }

    @available(*, unavailable)
    public required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

open class InlineCodeLineRenderer: TextLabel.LineRenderer {
    private weak var measuredLayout: TextLabel.Layout?
    private var hasInlineCode = false
    private var pillCache: [Int: (line: CTLine, pills: [Pill])] = [:]
    private static let backgroundKey = NSAttributedString.Key.inlineCodeBackground.rawValue as CFString
    private static let attachmentKey = NSAttributedString.Key.litextAttachment.rawValue as CFString

    private struct Pill { let background: InlineCodeBackground; var minX: CGFloat; var maxX: CGFloat; var range: NSRange }

    override open func drawBackground(of line: CTLine, at index: Int, in context: CGContext, layout: TextLabel.Layout) {
        if measuredLayout !== layout {
            measure(layout)
        }
        guard hasInlineCode else { return }
        let pills: [Pill]
        if let cached = pillCache[index], cached.line === line {
            pills = cached.pills
        } else {
            pills = Self.pills(of: line)
            pillCache[index] = (line, pills)
        }
        guard !pills.isEmpty else { return }

        let origin = context.textPosition, inset = InlineCode.wrappedEndInset
        context.saveGState()
        defer { context.restoreGState() }
        for pill in pills {
            let bg = pill.background
            let rect = CGRect(
                x: origin.x + pill.minX - inset, y: origin.y - bg.descent - InlineCode.verticalInset,
                width: pill.maxX - pill.minX + inset * 2, height: bg.ascent + bg.descent + InlineCode.verticalInset * 2
            )
            let radius = min(InlineCode.cornerRadius, rect.height / 2, rect.width / 2)
            context.setFillColor(bg.color.cgColor)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.fillPath()
        }
        context.textPosition = origin
    }

    private func measure(_ layout: TextLabel.Layout) {
        measuredLayout = layout
        pillCache.removeAll(keepingCapacity: true)
        let string = layout.attributedString
        var found = false
        string.enumerateAttribute(.inlineCodeBackground, in: NSRange(location: 0, length: string.length)) { value, _, stop in
            if value != nil {
                found = true; stop.pointee = true
            }
        }
        hasInlineCode = found
    }

    private static func pills(of line: CTLine) -> [Pill] {
        var pills: [Pill] = []
        for run in line.glyphRuns() {
            guard let background = run.attributeValue(for: backgroundKey) as? InlineCodeBackground,
                  run.attributeValue(for: attachmentKey) == nil,
                  let (start, end) = InlineCode.horizontalExtent(of: run)
            else { continue }
            let cfRange = CTRunGetStringRange(run)
            let range = NSRange(location: cfRange.location, length: cfRange.length)
            if let i = pills.firstIndex(where: {
                $0.background === background && (NSMaxRange($0.range) == range.location || NSMaxRange(range) == $0.range.location)
            }) {
                pills[i].minX = min(pills[i].minX, start)
                pills[i].maxX = max(pills[i].maxX, end)
                pills[i].range = NSUnionRange(pills[i].range, range)
            } else {
                pills.append(Pill(background: background, minX: start, maxX: end, range: range))
            }
        }
        pills.removeAll { $0.minX >= $0.maxX }
        return pills
    }
}
