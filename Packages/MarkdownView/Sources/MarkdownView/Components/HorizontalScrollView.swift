extension UIView {
    func hitTestChild(at point: CGPoint, in container: UIView, event: UIEvent?, fallbackToSelf: Bool = false) -> UIView? {
        let local = convert(point, from: container)
        guard bounds.contains(local) else { return nil }
        return hitTest(local, with: event) ?? (fallbackToSelf ? self : nil)
    }
}

/// Horizontal scroller with a 32pt-overflow `CALayer` mask so selection handles can extend past the frame.
final class HorizontalScrollView: UIScrollView {
    static let overflow: CGFloat = 32
    var blankLeadingWidth: CGFloat = 0, blankTrailingWidth: CGFloat = 0
    private let clipMask = CALayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        alwaysBounceVertical = false
        alwaysBounceHorizontal = false
        backgroundColor = .clear
        clipMask.backgroundColor = UIColor.black.cgColor
        layer.mask = clipMask
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var horizontalScrollOffset: CGFloat {
        contentOffset.x
    }

    var canScrollHorizontally: Bool {
        contentSize.width > bounds.width + 1
    }

    private func dragDelta(pointX: CGFloat, visible: CGRect) -> CGFloat? {
        pointX < visible.minX ? pointX - visible.minX : (pointX > visible.maxX ? pointX - visible.maxX : nil)
    }

    func autoScrollHorizontally(toFollowDragAt location: CGPoint, in label: TextLabelView, edgeWidth: CGFloat = 16) {
        guard contentSize.width > bounds.width,
              let delta = dragDelta(pointX: label.convert(location, to: self).x, visible: bounds.insetBy(dx: edgeWidth, dy: 0))
        else { return }
        setContentOffset(CGPoint(x: min(max(0, contentOffset.x + delta), contentSize.width - bounds.width), y: contentOffset.y), animated: false)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let minX = bounds.minX <= blankLeadingWidth ? bounds.minX - Self.overflow : bounds.minX
        let maxX = bounds.maxX >= contentSize.width - blankTrailingWidth ? bounds.maxX + Self.overflow : bounds.maxX
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        clipMask.frame = CGRect(x: minX, y: bounds.minY - Self.overflow, width: maxX - minX, height: bounds.height + Self.overflow * 2)
        CATransaction.commit()
    }
}
