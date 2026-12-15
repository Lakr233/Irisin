import QuartzCore

@MainActor
func withoutAnimation(_ changes: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    UIView.performWithoutAnimation(changes)
    CATransaction.commit()
}

extension UIView {
    func setCornerRadius(_ radius: CGFloat, maskedCorners: CACornerMask? = nil) {
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        if let maskedCorners {
            layer.maskedCorners = maskedCorners
        }
    }

    func place(at frame: CGRect, in parent: UIView) {
        withoutAnimation {
            self.frame = frame
            if superview !== parent {
                parent.addSubview(self)
            }
            layoutIfNeeded()
        }
    }

    func applyFrame(_ frame: CGRect) {
        guard self.frame != frame else { return }
        guard self.frame == .zero else { self.frame = frame; return }
        withoutAnimation {
            self.frame = frame
            layoutIfNeeded()
        }
    }
}

extension NSObject {
    func schedule(_ selector: Selector, after delay: TimeInterval) {
        cancelScheduled(selector)
        perform(selector, with: nil, afterDelay: delay)
    }

    func cancelScheduled(_ selector: Selector) {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: selector, object: nil)
    }
}
