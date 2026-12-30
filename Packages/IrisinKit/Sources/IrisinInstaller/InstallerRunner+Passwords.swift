import Foundation
import IrisinProtocol

extension InstallerRunner {
    func checkPasswords() -> Int32 {
        emit(.defaultPasswords(BootstrapPasswords(layout: layout).defaults()))
        return 0
    }

    /// Every account is tried, so the failure names all that still have the
    /// password they had.
    func changePassword(of accounts: [SystemAccount], to password: String) -> Int32 {
        emit(.phase(.applying))
        let passwords = BootstrapPasswords(layout: layout)
        var unchanged: [SystemAccount] = []
        var details: [String] = []
        for account in accounts {
            do {
                try passwords.change(account, to: password)
                emit(.notice("Changed the password of \(account.rawValue)"))
            } catch {
                unchanged.append(account)
                details.append(String(describing: error))
            }
        }
        guard unchanged.isEmpty else {
            let detail = Set(details).sorted().joined(separator: "; ")
            emit(.failure(.passwordNotChanged(accounts: unchanged, detail: detail)))
            return 1
        }
        return 0
    }
}
