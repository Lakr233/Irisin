import IrisinProtocol
import UIKit

/// The alert a launch ends with while root or mobile still has the password
/// every bootstrap ships with, and the change it offers.
enum DefaultPasswordAlert {
    private static var wasChecked = false

    /// Once per launch, however many windows open. The helper reads the
    /// password file, which mobile cannot; a bootstrap without one, or a
    /// daemon that does not answer, has nothing to say. Onboarding, or a
    /// sheet a link opened, is let finish first.
    static func presentIfNeeded(over interface: UIViewController) async {
        guard !wasChecked else { return }
        wasChecked = true
        let accounts = await accountsWithDefaultPassword()
        guard !accounts.isEmpty else { return }
        while interface.presentedViewController != nil {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        interface.presentConfirmation(
            title: "Insecure Configuration",
            message: "The default password “alpine” still works for \(names(of: accounts)). Anyone on the same network could use it to sign in over SSH and take control of this device.",
            confirmTitle: "Change Password",
            cancelTitle: "Close"
        ) {
            askForPassword(of: accounts, over: interface)
        }
    }

    private static func accountsWithDefaultPassword() async -> [SystemAccount] {
        var accounts: [SystemAccount] = []
        await PrivilegedBackend.run(.checkPasswords) { @MainActor event in
            if case let .defaultPasswords(found) = event {
                accounts = found
            }
        }
        return accounts
    }

    private static func askForPassword(of accounts: [SystemAccount], over interface: UIViewController) {
        let alert = UIAlertController(
            title: String(localized: "Change Password"),
            message: String(localized: "Enter a new password for \(names(of: accounts))."),
            preferredStyle: .alert
        )
        let change = UIAlertAction(title: String(localized: "Change Password"), style: .default) { [weak alert] _ in
            guard let password = alert?.textFields?.first?.text else { return }
            Task { await changePassword(of: accounts, to: password, over: interface) }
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
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(change)
        alert.preferredAction = change
        interface.presentAlert(alert)
    }

    private static func changePassword(
        of accounts: [SystemAccount],
        to password: String,
        over interface: UIViewController
    ) async {
        let reason = String(localized: "Verify that you own this device to change the password.")
        guard await OperationConfirmation.confirm(reason: reason) else { return }
        let outcome = await PrivilegedBackend.runMaintenance(.changePassword(accounts: accounts, password: password))
        interface.report(outcome, succeeded: "Password Changed", failed: "Unable to Change Password")
    }

    private static func names(of accounts: [SystemAccount]) -> String {
        String(list: accounts.map(\.rawValue))
    }
}
