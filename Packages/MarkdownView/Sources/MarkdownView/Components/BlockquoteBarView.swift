/// Identifies one blockquote's lines; must remain `NSObject` (FlowDown #452).
final class BlockquoteGroup: NSObject {}

/// Vertical bar drawn beside a blockquote.
final class BlockquoteBarView: UIView {
    static let width: CGFloat = 4
    private var theme: MarkdownTheme = .default

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        setCornerRadius(Self.width / 2)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTheme(_ theme: MarkdownTheme) {
        self.theme = theme
        backgroundColor = theme.colors.body.withAlphaComponent(0.1)
    }

    override func hitTest(_: CGPoint, with _: UIEvent?) -> UIView? {
        nil
    }
}
