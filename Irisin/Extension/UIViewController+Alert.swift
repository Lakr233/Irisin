//
//  UIViewController+Alert.swift
//  Irisin
//

import SnapKit
import UIKit

/// Two shapes cover nearly every alert in the app: a notice you acknowledge and
/// a question you answer.
///
/// Pass these methods the English catalog key (`"Error"`), not an
/// already-localized string, so Xcode extracts the key and `String(resolving:)`
/// resolves it against `HostEnvironment.strings`. The `String` overloads exist
/// for genuinely dynamic or already-formatted text — an error description, a
/// list of package names — which is passed straight to `UIAlertController`
/// without a second lookup.
extension UIViewController {
    func presentNotice(
        title: String.LocalizationValue,
        message: String.LocalizationValue,
        dismissTitle: String.LocalizationValue = "Dismiss",
        onDismiss: @escaping () -> Void = {}
    ) {
        presentNotice(
            resolvedTitle: String(resolving: title),
            message: String(resolving: message),
            dismissTitle: dismissTitle,
            onDismiss: onDismiss
        )
    }

    @_disfavoredOverload
    func presentNotice(
        title: String.LocalizationValue,
        message: String,
        dismissTitle: String.LocalizationValue = "Dismiss",
        onDismiss: @escaping () -> Void = {}
    ) {
        presentNotice(
            resolvedTitle: String(resolving: title),
            message: message,
            dismissTitle: dismissTitle,
            onDismiss: onDismiss
        )
    }

    func presentNotice(
        title: String.LocalizationValue,
        dismissTitle: String.LocalizationValue = "Dismiss",
        onDismiss: @escaping () -> Void = {}
    ) {
        presentNotice(
            resolvedTitle: String(resolving: title),
            message: nil,
            dismissTitle: dismissTitle,
            onDismiss: onDismiss
        )
    }

    func presentNotice(
        resolvedTitle: String,
        message: String?,
        dismissTitle: String.LocalizationValue = "Dismiss",
        onDismiss: @escaping () -> Void = {}
    ) {
        let resolvedMessage = message.flatMap { $0.isEmpty ? nil : $0 }
        let alert = UIAlertController(title: resolvedTitle, message: resolvedMessage, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(resolving: dismissTitle), style: .default) { _ in
            onDismiss()
        })
        presentAlert(alert)
    }

    func presentConfirmation(
        title: String.LocalizationValue,
        message: String.LocalizationValue,
        confirmTitle: String.LocalizationValue = "Confirm",
        cancelTitle: String.LocalizationValue = "Cancel",
        destructive: Bool = false,
        onCancel: @escaping () -> Void = {},
        onConfirm: @escaping () -> Void
    ) {
        presentConfirmation(
            resolvedTitle: String(resolving: title),
            resolvedMessage: String(resolving: message),
            resolvedConfirmTitle: String(resolving: confirmTitle),
            resolvedCancelTitle: String(resolving: cancelTitle),
            destructive: destructive,
            onCancel: onCancel,
            onConfirm: onConfirm
        )
    }

    @_disfavoredOverload
    func presentConfirmation(
        title: String.LocalizationValue,
        message: String,
        confirmTitle: String.LocalizationValue = "Confirm",
        cancelTitle: String.LocalizationValue = "Cancel",
        destructive: Bool = false,
        onConfirm: @escaping () -> Void
    ) {
        presentConfirmation(
            resolvedTitle: String(resolving: title),
            resolvedMessage: message,
            resolvedConfirmTitle: String(resolving: confirmTitle),
            resolvedCancelTitle: String(resolving: cancelTitle),
            destructive: destructive,
            onConfirm: onConfirm
        )
    }

    private func presentConfirmation(
        resolvedTitle: String,
        resolvedMessage: String,
        resolvedConfirmTitle: String,
        resolvedCancelTitle: String,
        destructive: Bool,
        onCancel: @escaping () -> Void = {},
        onConfirm: @escaping () -> Void
    ) {
        let message = resolvedMessage.isEmpty ? nil : resolvedMessage
        let alert = UIAlertController(title: resolvedTitle, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: resolvedCancelTitle, style: .cancel) { _ in
            onCancel()
        })
        let confirm = UIAlertAction(
            title: resolvedConfirmTitle,
            style: destructive ? .destructive : .default
        ) { _ in
            onConfirm()
        }
        alert.addAction(confirm)
        if !destructive {
            alert.preferredAction = confirm
        }
        presentAlert(alert)
    }

    /// A request with a better pick on offer: take it, go on as asked, or
    /// leave. Three buttons stack in the order they are added. Returns once
    /// the alert is gone, so whatever comes next can be presented. The
    /// message and `anywayTitle` arrive in the user's language.
    func askRecommendation(
        title: String.LocalizationValue,
        message: String,
        anywayTitle: String
    ) async -> RecommendationChoice {
        // a second tap while the first alert is up, or a page on its way
        // out: nothing would come up, and nothing would ever answer
        guard presentedViewController == nil, view.window != nil else { return .cancel }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: String(resolving: title),
                message: message.isEmpty ? nil : message,
                preferredStyle: .alert
            )
            let recommended = UIAlertAction(
                title: String(localized: "Select Recommended"),
                style: .default
            ) { _ in
                continuation.resume(returning: .recommended)
            }
            alert.addAction(recommended)
            alert.addAction(UIAlertAction(title: anywayTitle, style: .default) { _ in
                continuation.resume(returning: .anyway)
            })
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                continuation.resume(returning: .cancel)
            })
            alert.preferredAction = recommended
            presentAlert(alert)
        }
    }

    /// Presents a native alert with the interface's own tint adopted for
    /// embedded `IrisinKit` hosts.
    func presentAlert(_ alert: UIAlertController, animated: Bool = true, completion: (() -> Void)? = nil) {
        HostInterface.adopt(alert)
        present(alert, animated: animated, completion: completion)
    }

    /// Returns once the dismissal has finished. The SDK marks
    /// `dismiss(animated:completion:)` `NS_SWIFT_DISABLE_ASYNC`, so an
    /// `await` on it returns at once, while the sheet is still leaving and
    /// the next `present` would be refused.
    func dismissFinishing(animated: Bool) async {
        guard presentingViewController != nil else { return }
        await withCheckedContinuation { continuation in
            dismiss(animated: animated) { continuation.resume() }
        }
    }
}

/// The answer to `askRecommendation`.
enum RecommendationChoice {
    case recommended, anyway, cancel
}

/// A native modal alert for work the user has to wait through, built here
/// rather than at the call site so Xcode extracts the literal keys.
func progressAlert(
    title: String.LocalizationValue,
    message: String.LocalizationValue
) -> UIAlertController {
    let resolvedMessage = String(resolving: message)
    let alert = UIAlertController(
        title: String(resolving: title),
        message: resolvedMessage.isEmpty ? nil : resolvedMessage,
        preferredStyle: .alert
    )
    HostInterface.adopt(alert)
    return alert
}

/// A centered modal container for custom progress cards (`PackageProgressCard`,
/// `TranslationProgressController`).
final class ModalCardController: UIViewController {
    private let content: UIViewController

    init(contentViewController: UIViewController) {
        content = contentViewController
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        HostInterface.adopt(self)
        view.backgroundColor = .modalBackdrop

        let container = UIView()
        container.layer.cornerRadius = 24
        container.layer.cornerCurve = .continuous
        container.clipsToBounds = true
        view.addSubview(container)
        container.snp.makeConstraints { make in
            make.center.equalTo(view.safeAreaLayoutGuide)
            make.width.equalTo(290).priority(.high)
            make.leading.greaterThanOrEqualTo(view.safeAreaLayoutGuide).inset(24)
            make.trailing.lessThanOrEqualTo(view.safeAreaLayoutGuide).inset(24)
            make.top.greaterThanOrEqualTo(view.safeAreaLayoutGuide).inset(24)
            make.bottom.lessThanOrEqualTo(view.safeAreaLayoutGuide).inset(24)
        }

        addChild(content)
        container.addSubview(content.view)
        content.view.snp.makeConstraints { $0.edges.equalToSuperview() }
        content.didMove(toParent: self)
    }
}

extension UIImage {
    /// The app's own icon, read from the bundle's primary icon entry so it
    /// follows whatever Icon Composer renders.
    static let appIcon: UIImage? = {
        let icons = Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any]
        let primary = icons?["CFBundlePrimaryIcon"] as? [String: Any]
        guard let name = (primary?["CFBundleIconFiles"] as? [String])?.last else { return nil }
        return UIImage(named: name)
    }()
}
