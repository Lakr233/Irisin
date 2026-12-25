import AlertController
import UIKit

extension OperationController {
    /// The page's menu, at the leading edge for as long as the page lives.
    /// Built as it opens: the home screen work joins the log only once the
    /// operation has ended.
    func menuItem() -> UIBarButtonItem {
        let more = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"),
            menu: UIMenu(children: [
                UIDeferredMenuElement.uncached { [weak self] completion in
                    completion(self?.menuElements() ?? [])
                },
            ])
        )
        more.accessibilityLabel = String(localized: "More")
        return more
    }

    private func menuElements() -> [UIMenuElement] {
        let log = UIAction(title: String(localized: "View Full Log"), image: UIImage(systemName: "scroll")) { [weak self] _ in
            guard let self, let monitor else { return }
            navigationController?.pushViewController(OperationLogController(monitor: monitor), animated: true)
        }
        guard let monitor else { return [log] }
        if monitor.outcome?.succeeded == false, !isRecoveryMode {
            let ignore = UIAction(
                title: String(localized: "Ignore Script Errors and Retry"),
                image: UIImage(systemName: "exclamationmark.shield"),
                attributes: retrying ? .disabled : []
            ) { [weak self] _ in
                self?.retryIgnoringScriptFailures()
            }
            return [log, UIMenu(options: .displayInline, children: [ignore])]
        }
        // home screen work follows an install that happened, not one that is running or did not
        guard monitor.outcome?.succeeded == true, !monitor.requiresExit else { return [log] }
        var actions: [UIMenuElement] = []
        if HostActions.rebuildsIcons {
            actions.append(UIAction(
                title: String(localized: "Rebuild Icons"),
                image: UIImage(systemName: "square.grid.2x2")
            ) { [weak self] _ in self?.rebuildIcons() })
        }
        if HostActions.reloadsHomeScreen {
            actions.append(UIAction(
                title: String(localized: "Reload Home Screen"),
                image: UIImage(systemName: "arrow.clockwise")
            ) { [weak self] _ in self?.reloadHomeScreen() })
        }
        if HostActions.restartsProcesses {
            actions.append(UIAction(
                title: String(localized: "Restart Processes"),
                image: UIImage(systemName: "arrow.triangle.2.circlepath")
            ) { [weak self] _ in self?.restartProcesses() })
        }
        return actions.isEmpty ? [log] : [log, UIMenu(options: .displayInline, children: actions)]
    }

    func finishOperation(succeeded: Bool, ending: OperationMonitor.Ending) {
        // the status row says how it went; this button only says what it does
        let button = switch ending {
        case .reloadHomeScreen:
            reloadButton()
        case .close, .updateApp:
            UIBarButtonItem(
                image: UIImage(systemName: "checkmark"),
                primaryAction: UIAction { [weak self] _ in
                    guard let self else { return }
                    if ending == .updateApp {
                        exitForUpgrade()
                    } else {
                        dismiss(animated: true)
                    }
                }
            ).then { $0.accessibilityLabel = String(localized: "Done") }
        }
        button.style = .done
        HostInterface.adopt(prominent: button)
        // Try Again tapped before the button came holds it too (`retrying`)
        button.isEnabled = !retrying
        button.accessibilityValue = succeeded
            ? String(localized: "Operation completed.")
            : String(localized: "Operation failed. Try again.")
        navigationItem.rightBarButtonItems = [button]
    }

    /// The tweaks changed: a tap reloads the home screen, and touching and
    /// holding offers to close the page without it.
    private func reloadButton() -> UIBarButtonItem {
        let reason = String(localized: "Changed tweaks take effect after the home screen reloads.")
        let button = UIBarButtonItem(
            title: String(localized: "Reload Home Screen"),
            image: nil,
            primaryAction: UIAction { [weak self] _ in self?.reloadHomeScreen() },
            menu: UIMenu(title: reason, children: [
                UIAction(
                    title: String(localized: "Skip for Now"),
                    image: UIImage(systemName: "xmark")
                ) { [weak self] _ in self?.dismiss(animated: true) },
            ])
        )
        button.accessibilityHint = reason
        return button
    }

    /// The page closes, then the home screen restarts and this app with it.
    private func reloadHomeScreen() {
        dismiss(animated: true) { HostActions.reloadHomeScreen() }
    }

    private func rebuildIcons() {
        let progress = progressAlert(
            title: "Rebuilding Icons…",
            message: "Rebuilding home screen icons will take some time."
        )
        present(progress, animated: true) { [weak self] in
            Task { [weak self] in
                let outcome = await HostActions.rebuildIcons()
                progress.dismiss(animated: true) {
                    self?.report(outcome, succeeded: "Icons rebuilt", failed: "Unable to Rebuild Icons")
                }
            }
        }
    }

    private func restartProcesses() {
        Task { [weak self] in
            let outcome = await HostActions.restartProcesses()
            self?.report(outcome, succeeded: "Processes restarted", failed: "Unable to Restart Processes")
        }
    }

    private func exitForUpgrade() {
        HostActions.finishUpdate(
            from: self,
            registering: monitor?.operation.transaction.installsSelf ?? false
        )
    }
}
