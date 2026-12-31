import IrisinProtocol
import UIKit

/// The alert while root or mobile still has the password every bootstrap
/// ships with, and the change it offers. A launch ends with it, and so does
/// the installation of the jailbreak's manifest (`BootstrapInstallController`),
/// which may be what brought the password file.
enum DefaultPasswordAlert {
    /// The alert has been up since the app launched, wherever it was: the
    /// launch does not say again what the installation just did.
    private static var wasShown = false

    /// Once per launch, however many windows open. Onboarding, or a sheet a
    /// link opened, is let finish first, and the password is read after it:
    /// what was installed or changed there counts.
    static func presentAtLaunch(over interface: UIViewController) async {
        while !wasShown {
            guard interface.presentedViewController == nil else {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                continue
            }
            let accounts = await accountsWithDefaultPassword()
            guard !accounts.isEmpty else { return }
            // a sheet that came up while the helper read is waited for too
            guard !wasShown, interface.presentedViewController == nil else { continue }
            await warn(of: accounts, over: interface)
        }
    }

    /// Reads the passwords now and warns over `page` when one is the default.
    /// False when the user set out to change it and it was not changed, which
    /// keeps a page that was about to close; Close on the alert does not.
    @discardableResult
    static func presentIfNeeded(over page: UIViewController) async -> Bool {
        let accounts = await accountsWithDefaultPassword()
        // with something else up, or the page gone, no alert would appear and
        // nothing would answer
        guard !accounts.isEmpty, page.presentedViewController == nil, page.view.window != nil else { return true }
        return await warn(of: accounts, over: page)
    }

    /// The helper reads the password file, which mobile cannot; a bootstrap
    /// without one, or a daemon that does not answer, has nothing to say.
    private static func accountsWithDefaultPassword() async -> [SystemAccount] {
        var accounts: [SystemAccount] = []
        await PrivilegedBackend.run(.checkPasswords) { @MainActor event in
            if case let .defaultPasswords(found) = event {
                accounts = found
            }
        }
        return accounts
    }

    @discardableResult
    private static func warn(of accounts: [SystemAccount], over page: UIViewController) async -> Bool {
        wasShown = true
        let wantsChange = await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: String(localized: "Insecure Configuration"),
                message: String(localized: "The default password “alpine” still works for \(names(of: accounts)). Anyone on the same network could use it to sign in over SSH and take control of this device."),
                preferredStyle: .alert
            )
            let change = UIAlertAction(title: String(localized: "Change Password"), style: .default) { _ in
                continuation.resume(returning: true)
            }
            alert.addAction(UIAlertAction(title: String(localized: "Close"), style: .cancel) { _ in
                continuation.resume(returning: false)
            })
            alert.addAction(change)
            alert.preferredAction = change
            page.presentAlert(alert)
        }
        guard wantsChange else { return true }
        guard let password = await newPassword(for: accounts, over: page) else { return false }
        return await changePassword(of: accounts, to: password, over: page)
    }

    /// Nil when the user cancels.
    private static func newPassword(for accounts: [SystemAccount], over page: UIViewController) async -> String? {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(
                title: String(localized: "Change Password"),
                message: String(localized: "Enter a new password for \(names(of: accounts))."),
                preferredStyle: .alert
            )
            let change = UIAlertAction(title: String(localized: "Change Password"), style: .default) { [weak alert] _ in
                continuation.resume(returning: alert?.textFields?.first?.text)
            }
            change.isEnabled = false
            let update = UIAction { [weak alert, weak change] _ in
                let entries = alert?.textFields?.map { $0.text ?? "" } ?? []
                change?.isEnabled = Set(entries).count == 1 && entries.allSatisfy(SystemAccount.accepts)
            }
            for placeholder in [String(localized: "New Password"), String(localized: "Confirm Password")] {
                alert.addTextField { field in
                    field.placeholder = placeholder
                    field.isSecureTextEntry = true
                    field.addAction(update, for: .editingChanged)
                }
            }
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in
                continuation.resume(returning: nil)
            })
            alert.addAction(change)
            alert.preferredAction = change
            page.presentAlert(alert)
        }
    }

    private static func changePassword(
        of accounts: [SystemAccount],
        to password: String,
        over page: UIViewController
    ) async -> Bool {
        let reason = String(localized: "Verify that you own this device to change the password.")
        guard await OperationConfirmation.confirm(reason: reason) else { return false }
        let outcome = await PrivilegedBackend.runMaintenance(.changePassword(accounts: accounts, password: password))
        page.report(outcome, succeeded: "Password Changed", failed: "Unable to Change Password")
        return outcome.succeeded
    }

    private static func names(of accounts: [SystemAccount]) -> String {
        String(list: accounts.map(\.rawValue))
    }
}
