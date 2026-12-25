import Foundation

/// A directory in another app's sandbox made ready to be a packages' `/`
/// (`BootstrapLayout.Kind.contained`). What a jailbreak's bootstrap would
/// have brought is made here instead.
package enum ContainedRoot {
    /// Where a tweak's library and filter go. One directory under two names:
    /// the older one is a link, as every bootstrap has it.
    package static let tweakDirectory = "/usr/lib/TweakInject"
    package static let substrateDirectory = "/Library/MobileSubstrate/DynamicLibraries"

    /// Before the first job of a process: what an interrupted run left is
    /// undone, then the record of iOS is brought up to date and the
    /// directories are made. In that order, since a recovery puts back files
    /// as they were.
    package static func prepare(at root: String, firmware: String, architecture: String) throws {
        let layout = BootstrapLayout(kind: .contained(root: root))
        let database = URL(fileURLWithPath: layout.resolve("/Library/dpkg"))
        try FileManager.default.createDirectory(at: database, withIntermediateDirectories: true)
        let frontend = try DpkgLock(path: database.appendingPathComponent("lock-frontend").path)
        defer { frontend.close() }
        let backend = try DpkgLock(path: database.appendingPathComponent("lock").path)
        defer { backend.close() }
        try PackageFilesystem(root: URL(fileURLWithPath: root), layout: layout, database: database).recover()
        try FirmwareRecord.write(version: firmware, architecture: architecture, under: root)
        try makeDirectories(layout)
    }

    /// The two names of the tweak directory. Something else a user or a
    /// package put at the older name is left as it is.
    static func makeDirectories(_ layout: BootstrapLayout) throws {
        let files = FileManager.default
        try files.createDirectory(atPath: layout.resolve(tweakDirectory), withIntermediateDirectories: true)
        let link = layout.resolve(substrateDirectory)
        try files.createDirectory(
            atPath: (link as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        var info = stat()
        guard lstat(link, &info) != 0 else { return }
        try files.createSymbolicLink(
            atPath: link,
            withDestinationPath: layout.linkText(tweakDirectory, at: substrateDirectory)
        )
    }

    /// The directories above, and what they are in: packages list them, and
    /// removing the last tweak must not take them away from the app that
    /// watches them.
    static func isScaffolding(_ path: String) -> Bool {
        [tweakDirectory, substrateDirectory].contains { $0 == path || $0.hasPrefix(path + "/") }
    }
}
