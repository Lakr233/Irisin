import Foundation
@testable import IrisinInstaller
import IrisinProtocol
import Testing

/// What installing a base system leaves undone: `pwd_mkdb`, which no
/// package's own script runs.
struct AccountDatabasesTests {
    private static let master = "mobile:x:501:501::0:0:Mobile User:/var/mobile:/usr/bin/zsh\n"
    private let fixture: NativeInstallFixture

    init() throws {
        fixture = try NativeInstallFixture()
    }

    private var layout: BootstrapLayout {
        .init(kind: .roothide(jbroot: fixture.root.path))
    }

    /// `system-cmds`' tool: it makes both databases from the text it is told
    /// of, run at the root as a vroot program sees it.
    private func installTool(exiting status: Int = 0) throws {
        let tool = fixture.root.appendingPathComponent("usr/sbin/pwd_mkdb")
        try FileManager.default.createDirectory(at: tool.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
        #!/bin/sh
        echo "$*" >> usr/sbin/pwd_mkdb.log
        if [ \(status) != 0 ]; then echo "pwd_mkdb: no space"; exit \(status); fi
        cp ".$2" etc/pwd.db && cp ".$2" etc/spwd.db

        """.write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
    }

    private func write(_ text: String, to path: String) throws {
        let url = fixture.root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// A Bootstrap Install of `base`, which brings the text.
    private func installBase(dryRun: Bool = false) throws -> (status: Int32, events: [InstallerEvent]) {
        let base = try fixture.package("base", files: ["etc/master.passwd": Self.master])
        var events: [InstallerEvent] = []
        let status = InstallerRunner(installRoot: fixture.root.path, layout: layout) { events.append($0) }
            .run(.transaction(.init(install: [base], remove: [], dryRun: dryRun, bootstrapInstall: true)))
        return (status, events)
    }

    @Test func aBaseSystemEndsWithItsDatabases() throws {
        try installTool()
        let run = try installBase()
        #expect(run.status == 0, "\(run.events)")
        #expect(try fixture.text("usr/sbin/pwd_mkdb.log") == "-p /etc/master.passwd\n")
        #expect(try fixture.text("etc/pwd.db") == Self.master)
        #expect(try fixture.text("etc/spwd.db") == Self.master)
    }

    /// `chown mobile:mobile` in a script finds no mobile without them.
    @Test func aBootstrapInstallMakesThemBeforeTheFirstScript() throws {
        try installTool()
        let root = fixture.root.path
        // the root's shell, which reads a path as a vroot program does
        try write("#!/bin/sh\nscript=$1; shift; exec /bin/sh \"\(root)$script\" \"$@\"\n", to: "bin/sh")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root + "/bin/sh")
        let look = "#!/bin/sh\n[ -f \"\(root)/etc/pwd.db\" ] && [ -f \"\(root)/etc/spwd.db\" ]\n"
        let install = try [
            fixture.package("a.script", controls: ["preinst": look, "postinst": look]),
            fixture.package("base", files: ["etc/master.passwd": Self.master]),
        ]
        var events: [InstallerEvent] = []
        let status = InstallerRunner(installRoot: root, layout: layout) { events.append($0) }
            .run(.transaction(.init(install: install, remove: [], bootstrapInstall: true)))
        #expect(status == 0, "\(events)")
        #expect(try fixture.text("usr/sbin/pwd_mkdb.log") == "-p /etc/master.passwd\n", "made once")
    }

    @Test func aDryRunMakesNothing() throws {
        try installTool()
        try write(Self.master, to: "etc/master.passwd")
        #expect(try installBase(dryRun: true).status == 0)
        #expect(throws: (any Error).self) { try fixture.text("usr/sbin/pwd_mkdb.log") }
    }

    /// The packages are installed all the same, and the run says what is not.
    @Test func aToolThatFailsIsAWarning() throws {
        try installTool(exiting: 1)
        let run = try installBase()
        #expect(run.status == 0)
        #expect(run.events.contains(.warning(.accountsNotReady(
            detail: "pwd_mkdb: no space: pwd_mkdb exited with status 1"
        ))))
        #expect(try fixture.status("base") == "install ok installed")
    }

    @Test func databasesThatAreThereAreLeftAlone() throws {
        try installTool()
        try write(Self.master, to: "etc/master.passwd")
        try write("the owner's", to: "etc/pwd.db")
        #expect(try AccountDatabases(layout: layout).makeIfMissing(), "one of two is not enough")
        try write("the owner's", to: "etc/spwd.db")
        #expect(try !AccountDatabases(layout: layout).makeIfMissing())
        #expect(try fixture.text("etc/spwd.db") == "the owner's")
    }

    @Test func nothingIsMadeBeforeItsPackagesAreThere() throws {
        #expect(try !AccountDatabases(layout: layout).makeIfMissing())
        try write(Self.master, to: "etc/master.passwd")
        #expect(try !AccountDatabases(layout: layout).makeIfMissing())
        try installTool()
        #expect(try !AccountDatabases(layout: .init(kind: .none)).makeIfMissing(), "the system's own accounts")
        #expect(try AccountDatabases(layout: layout).makeIfMissing())
    }
}
