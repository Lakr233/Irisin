/// Tappable table control whose hit area can exceed the glyph drawn in `glyphFrame`.
final class TableTapControl: UIControl {
    var handler: (() -> Void)?
    private let imageView = UIImageView()
    var glyphFrame: CGRect = .zero {
        didSet {
            if oldValue != glyphFrame {
                imageView.frame = glyphFrame
            }
        }
    }

    var symbolImage: UIImage? {
        imageView.image
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(imageView)
        backgroundColor = .clear
        imageView.contentMode = .center
        imageView.tintColor = .label
        imageView.isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        addTarget(self, action: #selector(fire), for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setSymbol(_ name: String?) {
        guard let name else { imageView.image = nil; return }
        let size = TableHeaderAccessory.glyphSize - 2
        imageView.image = UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium))
    }

    func setAccessibleTitle(_ title: String?) {
        accessibilityLabel = title
    }

    func performTap() {
        handler?()
    }

    @objc private func fire() {
        handler?()
    }

    override func accessibilityActivate() -> Bool {
        handler?()
        return handler != nil
    }
}
