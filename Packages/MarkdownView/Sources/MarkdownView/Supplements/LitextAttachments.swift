import MarkdownParser

/// Attachment for a code block or table; compares via NSObject `-isEqual:`/`-hash` (FlowDown #452).
final class ContextViewAttachment: TextLabel.Attachment {
    struct Appearance: Equatable, @unchecked Sendable {
        enum Kind: Equatable {
            case code(language: String, content: String)
            case table(cells: [[NSAttributedString]], columnAlignments: [RawTableColumnAlignment])
        }

        let kind: Kind
        let theme: MarkdownTheme
        let size: CGSize

        @MainActor static func of(_ codeView: CodeView) -> Self {
            .init(kind: .code(language: codeView.language, content: codeView.content), theme: codeView.theme, size: codeView.intrinsicContentSize)
        }

        @MainActor static func of(_ tableView: TableView) -> Self {
            .init(
                kind: .table(cells: tableView.contents, columnAlignments: tableView.columnAlignments),
                theme: tableView.theme,
                size: CGSize(width: tableView.naturalContentWidth, height: tableView.intrinsicContentHeight)
            )
        }
    }

    nonisolated let appearance: Appearance
    private nonisolated(unsafe) let representation: NSAttributedString

    init(representation: NSAttributedString, appearance: Appearance) {
        self.appearance = appearance
        self.representation = representation.copy() as! NSAttributedString
        super.init()
    }

    override func attributedStringRepresentation() -> NSAttributedString {
        representation
    }

    override nonisolated func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? ContextViewAttachment else { return false }
        return self === other || (appearance == other.appearance && representation.isEqual(to: other.representation))
    }

    override nonisolated var hash: Int {
        var hasher = Hasher()
        hasher.combine(representation.string)
        hasher.combine(appearance.size.width)
        hasher.combine(appearance.size.height)
        return hasher.finalize()
    }
}

/// Viewless value-compared attachment; uses NSObject `-isEqual:`/`-hash` (FlowDown #452).
private final class HolderAttachment: TextLabel.Attachment {
    private nonisolated(unsafe) let representation: NSAttributedString
    private nonisolated let fixedSize: CGSize
    private nonisolated let fixedDescent: CGFloat?

    init(attrString: NSAttributedString, size: CGSize, descent: CGFloat?) {
        representation = attrString.copy() as! NSAttributedString
        fixedSize = size
        fixedDescent = descent
        super.init()
        self.size = size
        self.descent = descent
    }

    override func attributedStringRepresentation() -> NSAttributedString {
        representation
    }

    override nonisolated func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? HolderAttachment else { return false }
        return self === other || (fixedSize == other.fixedSize && fixedDescent == other.fixedDescent && representation.isEqual(to: other.representation))
    }

    override nonisolated var hash: Int {
        representation.string.hashValue
    }
}

extension TextLabel.Attachment {
    static func hold(attrString: NSAttributedString, size: CGSize = .zero, descent: CGFloat? = nil) -> TextLabel.Attachment {
        HolderAttachment(attrString: attrString, size: size, descent: descent)
    }
}

/// Value-compared list marker / thematic break drawing action (NSObject `-isEqual:`/`-hash`, FlowDown #452).
final class MarkLineDrawingAction: TextLabel.LineDrawingAction {
    enum Mark: Hashable { case bullet(depth: Int), numbered(Int), checkbox(isDone: Bool), thematicBreak }

    nonisolated let mark: Mark
    nonisolated let theme: MarkdownTheme
    nonisolated let owner: ObjectIdentifier?

    init(mark: Mark, theme: MarkdownTheme, owner: ObjectIdentifier?, action: @escaping (CGContext, CTLine, CGPoint) -> Void) {
        self.mark = mark
        self.theme = theme
        self.owner = owner
        super.init(action: action)
    }

    override nonisolated func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? MarkLineDrawingAction else { return false }
        return other === self || (mark == other.mark && owner == other.owner && theme == other.theme)
    }

    override nonisolated var hash: Int {
        mark.hashValue
    }
}
