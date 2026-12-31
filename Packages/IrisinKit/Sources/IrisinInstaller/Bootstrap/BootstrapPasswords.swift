import Darwin
import Foundation
import IrisinProtocol

/// The passwords of a bootstrap's own accounts: `etc/master.passwd`, which
/// root alone can read, and the databases its `pwd_mkdb` makes from it.
///
/// Not every bootstrap has the file. One without it has no password of its
/// own to be the default, and iOS's, on the sealed system volume, is no
/// one's to change.
struct BootstrapPasswords {
    let layout: BootstrapLayout

    /// The accounts whose password is `SystemAccount.defaultPassword`.
    func defaults() -> [SystemAccount] {
        let file = layout.resolve(layout.bootstrapPath("/etc/master.passwd"))
        guard let contents = FileManager.default.contents(atPath: file) else { return [] }
        var hashes: [String: String] = [:]
        for line in String(decoding: contents, as: UTF8.self).split(separator: "\n") {
            let fields = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3 else { continue }
            hashes[String(fields[0])] = String(fields[1])
        }
        return SystemAccount.allCases.filter { account in
            hashes[account.rawValue].map { Self.matches(SystemAccount.defaultPassword, hash: $0) } ?? false
        }
    }

    /// `pw usermod <account> -h 0`, the password on its standard input. `pw`
    /// hashes it the way the bootstrap's `sudo` and `sshd` read it, and
    /// brings the databases up to date, which it has to find the account in
    /// first.
    ///
    /// Only the default password is ever replaced, and that is read here,
    /// whatever the client was told or says: a password the owner chose is
    /// not one a client can set again.
    func change(_ account: SystemAccount, to password: String) throws {
        guard defaults().contains(account) else {
            throw PackageFailure("the current password is not the default one")
        }
        #if targetEnvironment(simulator)
            throw PackageFailure("pw is not run in the simulator")
        #else
            try AccountDatabases(layout: layout).makeIfMissing()
            var output: [String] = []
            let status = try ToolSpawn.run(
                executable: layout.tool("/usr/sbin/pw"),
                arguments: ["pw", "usermod", account.rawValue, "-h", "0"],
                environment: layout.rootEnvironment,
                workingDirectory: layout.tool("/"),
                input: password + "\n"
            ) { output.append($0) }
            guard status == 0 else {
                throw PackageFailure((output + ["pw exited with status \(status)"]).joined(separator: ": "))
            }
            guard !defaults().contains(account) else {
                throw PackageFailure("pw left the default password in place")
            }
        #endif
    }

    /// The two forms a bootstrap's file has: the traditional one it ships
    /// with, which libSystem's crypt(3) knows, and SHA-512 crypt, which its
    /// `passwd` and `pw` write. Any other is not the default's.
    static func matches(_ password: String, hash: String) -> Bool {
        if hash.hasPrefix(SHA512Crypt.prefix) {
            return SHA512Crypt.matches(password, hash: hash)
        }
        guard hash.utf8.count == 13, let computed = crypt(password, hash) else { return false }
        return String(cString: computed) == hash
    }
}
