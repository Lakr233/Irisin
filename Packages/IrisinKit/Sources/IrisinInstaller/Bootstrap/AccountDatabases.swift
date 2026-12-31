import Foundation

/// `etc/pwd.db` and `etc/spwd.db`, where every program of a bootstrap looks
/// an account up (`BootstrapAccounts`). Without them `pw` and `sudo` know no
/// mobile, and sshd's first connection makes no host key.
///
/// No package makes them. `base` brings the text they are made from and
/// `system-cmds` the tool, whose own postinst runs it for an upgrade from
/// before 950-2 alone. A bootstrap that comes as one archive has a script for
/// it; one whose packages Irisin installed has nobody else. So a Bootstrap
/// Install makes them before the first script, which may `chown` by name, and
/// every other transaction once it is done.
struct AccountDatabases {
    let layout: BootstrapLayout

    /// Only what is missing is made. Databases that are there have the
    /// passwords that count, whatever the date of the text beside them says.
    /// False when nothing was missing, or the packages it takes are not all
    /// installed.
    @discardableResult
    func makeIfMissing() throws -> Bool {
        // without a bootstrap the accounts are the system's own
        guard layout.kind != .none else { return false }
        let files = FileManager.default
        let text = layout.bootstrapPath("/etc/master.passwd")
        let tool = layout.tool("/usr/sbin/pwd_mkdb")
        let isMissing = ["/etc/pwd.db", "/etc/spwd.db"].contains { !files.fileExists(atPath: layout.tool($0)) }
        guard isMissing, files.fileExists(atPath: layout.resolve(text)), files.isExecutableFile(atPath: tool) else {
            return false
        }
        #if targetEnvironment(simulator)
            return false
        #else
            var output: [String] = []
            let status = try ToolSpawn.run(
                executable: tool,
                arguments: ["pwd_mkdb", "-p", text],
                environment: layout.rootEnvironment,
                workingDirectory: layout.tool("/")
            ) { output.append($0) }
            guard status == 0 else {
                throw PackageFailure((output + ["pwd_mkdb exited with status \(status)"]).joined(separator: ": "))
            }
            return true
        #endif
    }
}
