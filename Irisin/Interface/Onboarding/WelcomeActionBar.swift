//
//  WelcomeActionBar.swift
//  Irisin
//

import SnapKit
import Then
import UIKit

/// The bar under every onboarding page: a rule over a blur, the page's
/// button, and under it a plain one when the page offers a way past it.
final class WelcomeActionBar: UIView {
    private let button = UIButton(type: .system)
    private var secondary: UIButton?

    init(
        title: String,
        secondaryTitle: String? = nil,
        action: @escaping () -> Void,
        secondaryAction: @escaping () -> Void = {}
    ) {
        super.init(frame: .zero)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .regular))
        let rule = UIView().then { $0.backgroundColor = .separator }
        addSubview(blur)
        addSubview(rule)
        addSubview(button)

        blur.snp.makeConstraints { x in
            x.edges.equalToSuperview()
        }
        rule.snp.makeConstraints { x in
            x.top.leading.trailing.equalToSuperview()
            x.height.equalTo(0.5)
        }
        button.snp.makeConstraints { x in
            x.top.equalTo(rule.snp.bottom).offset(12)
            x.leading.trailing.equalToSuperview().inset(24)
            x.height.equalTo(48)
        }
        if let secondaryTitle {
            var plain = UIButton.Configuration.plain()
            plain.baseForegroundColor = .buttonNormal
            plain.title = secondaryTitle
            let secondary = UIButton(configuration: plain)
            secondary.titleLabel?.font = WelcomeStyle.subtitleFont
            secondary.addAction(UIAction { _ in secondaryAction() }, for: .touchUpInside)
            addSubview(secondary)
            self.secondary = secondary
            secondary.snp.makeConstraints { x in
                x.top.equalTo(button.snp.bottom).offset(4)
                x.leading.trailing.equalToSuperview().inset(24)
                x.height.equalTo(44)
                x.bottom.equalTo(safeAreaLayoutGuide).inset(16)
            }
        } else {
            button.snp.makeConstraints { x in
                x.bottom.equalTo(safeAreaLayoutGuide).inset(28)
            }
        }

        button.layer.cornerRadius = 12
        button.clipsToBounds = true
        button.titleLabel?.font = WelcomeStyle.buttonFont
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .large
        configuration.baseBackgroundColor = .buttonNormal
        configuration.baseForegroundColor = .onAccent
        configuration.title = title
        button.configuration = configuration
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    /// The page's button says `title` from now on, and the plain one shows or
    /// not. The bar keeps the plain button's room either way, so the page
    /// above it never moves.
    func update(title: String, showsSecondary: Bool) {
        button.configuration?.title = title
        guard let secondary, secondary.isUserInteractionEnabled != showsSecondary else { return }
        secondary.isUserInteractionEnabled = showsSecondary
        secondary.accessibilityElementsHidden = !showsSecondary
        UIView.animate(withDuration: 0.25) { secondary.alpha = showsSecondary ? 1 : 0 }
    }
}
