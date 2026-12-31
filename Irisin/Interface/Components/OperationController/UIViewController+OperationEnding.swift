//
//  UIViewController+OperationEnding.swift
//  Irisin
//

import UIKit

extension OperationMonitor {
    /// The run's own ending, but a page whose earlier run changed the tweaks
    /// still has them to load when this one changed none.
    func ending(followingTweakChange: Bool) -> Ending {
        let ending = ending == .close && followingTweakChange ? .reloadHomeScreen : ending
        // nothing to offer where nobody reloads it
        return ending == .reloadHomeScreen && !HostActions.reloadsHomeScreen ? .close : ending
    }
}

/// How a page that ran an operation closes: the operation page, and the
/// installation of the jailbreak's manifest.
extension UIViewController {
    /// Done, Done that leaves after an update of Irisin, or Reload Home
    /// Screen. `leaving` is handed what a tap does, for a page with something
    /// to ask before it goes.
    func closingButton(
        of monitor: OperationMonitor,
        ending: OperationMonitor.Ending,
        leaving: @escaping (@escaping () -> Void) -> Void = { $0() }
    ) -> UIBarButtonItem {
        let button = switch ending {
        case .reloadHomeScreen:
            reloadButton(leaving: leaving)
        case .close, .updateApp:
            UIBarButtonItem(
                image: UIImage(systemName: "checkmark"),
                primaryAction: UIAction { [weak self] _ in
                    leaving {
                        guard let self else { return }
                        if ending == .updateApp {
                            HostActions.finishUpdate(
                                from: self,
                                registering: monitor.operation.transaction.installsSelf
                            )
                        } else {
                            self.dismiss(animated: true)
                        }
                    }
                }
            ).then { $0.accessibilityLabel = String(localized: "Done") }
        }
        button.style = .done
        HostInterface.adopt(prominent: button)
        button.accessibilityValue = monitor.outcome?.succeeded == true
            ? String(localized: "Operation completed.")
            : String(localized: "Operation failed. Try again.")
        return button
    }

    /// The tweaks changed: a tap reloads the home screen, and touching and
    /// holding offers to close the page without it.
    private func reloadButton(leaving: @escaping (@escaping () -> Void) -> Void) -> UIBarButtonItem {
        let reason = String(localized: "Changed tweaks take effect after the home screen reloads.")
        let button = UIBarButtonItem(
            title: String(localized: "Reload Home Screen"),
            image: nil,
            primaryAction: UIAction { [weak self] _ in
                leaving { self?.dismissReloadingHomeScreen() }
            },
            menu: UIMenu(title: reason, children: [
                UIAction(
                    title: String(localized: "Skip for Now"),
                    image: UIImage(systemName: "xmark")
                ) { [weak self] _ in
                    leaving { self?.dismiss(animated: true) }
                },
            ])
        )
        button.accessibilityHint = reason
        return button
    }

    /// The page closes, then the home screen restarts and this app with it.
    func dismissReloadingHomeScreen() {
        dismiss(animated: true) { HostActions.reloadHomeScreen() }
    }
}
