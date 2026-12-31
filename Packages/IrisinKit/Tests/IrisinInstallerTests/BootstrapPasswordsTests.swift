import Foundation
@testable import IrisinInstaller
import IrisinProtocol
import Testing

/// A roothide root with an `etc/master.passwd`, and a `pw` that records what
/// it was given and writes the hash it was told to.
private final class PasswordFixture {
    /// "alpine", as every bootstrap ships it.
    static let shipped = "/smx7MYTQIi2M"
    /// "alpine" and "Correct-horse-9", as a RootHide device's `pw` wrote them.
    static let alpine = "$6$k2XAnEHBqQ1Ct2aM$IzPj/Mw0ptA.34cQ9KGGYC1DBaY/E2JTMaBGpRkWwzxV6mqIbJlDN3fWuEpItyuVjfX6CcIkKq/qE7Lo1r/ST0"
    static let changed = "$6$k2XAnEHBqQ1Ct2aM$nr3VOM16R4Snt4XgrBGnlPZcY2w9PMvw6MDiu6KccFHGQ2DxXKObBatBILPyW4KurwfgNVPBTwTRufup9m8Cs/"

    let root: String
    var events: [InstallerEvent] = []

    init(root hash: String? = nil, mobile: String? = nil) throws {
        root = try Scratch.installRoot()
        guard let hash, let mobile else { return }
        try FileManager.default.createDirectory(atPath: root + "/etc", withIntermediateDirectories: true)
        try """
        # a comment
        nobody:*:-2:-2::0:0:Unprivileged User:/var/empty:/usr/bin/false
        root:\(hash):0:0::0:0:System Administrator:/var/root:/bin/sh
        mobile:\(mobile):501:501::0:0:Mobile User:/var/mobile:/bin/sh

        """.write(toFile: root + "/etc/master.passwd", atomically: true, encoding: .utf8)
    }

    deinit {
        try? FileManager.default.removeItem(atPath: root)
    }

    /// Refuses `refusing`, as `pw` does an account it does not know.
    func installPw(writing hash: String, refusing: String = "nobody") throws {
        try FileManager.default.createDirectory(atPath: root + "/usr/sbin", withIntermediateDirectories: true)
        let tool = root + "/usr/sbin/pw"
        try """
        #!/bin/sh
        read -r password
        echo "$* $password" >> usr/sbin/pw.log
        if [ "$2" = \(refusing) ]; then echo "pw: no such user"; exit 67; fi
        /usr/bin/sed -i '' "s|^$2:[^:]*:|$2:"'\(hash)'":|" etc/master.passwd

        """.write(toFile: tool, atomically: true, encoding: .utf8)
        chmod(tool, 0o755)
    }

    func run(_ job: InstallerJob) -> Int32 {
        let layout = BootstrapLayout(kind: .roothide(jbroot: root))
        return InstallerRunner(installRoot: root, layout: layout) { self.events.append($0) }.run(job)
    }

    func defaults() -> [SystemAccount]? {
        events = []
        guard run(.checkPasswords) == 0, case let .defaultPasswords(accounts) = events.first else { return nil }
        return accounts
    }

    var pwLog: String {
        (try? String(contentsOfFile: root + "/usr/sbin/pw.log", encoding: .utf8)) ?? ""
    }
}

/// One at a time: crypt(3) answers in one static buffer. The helper has one
/// thread that asks it.
@Suite(.serialized)
struct BootstrapPasswordsTests {
    @Test func bothFormsOfAHashAreRead() {
        #expect(BootstrapPasswords.matches("alpine", hash: PasswordFixture.shipped))
        #expect(BootstrapPasswords.matches("alpine", hash: PasswordFixture.alpine))
        #expect(BootstrapPasswords.matches("Correct-horse-9", hash: PasswordFixture.changed))
        // the specification's own, as OpenSSL writes it
        #expect(BootstrapPasswords.matches(
            "Hello world!",
            hash: "$6$saltstring$svn8UoSVapNtMuq1ukKS4tPQd8iKwSMHWjl/O817G3uBnIFNjnQJuesI68u4OTLiBFdcbYEdFCoEOfaS35inz1"
        ))
        for hash in [PasswordFixture.changed, "/smx7MYTQIi2N", "*", "", "$6$", "$6$k2XAnEHBqQ1Ct2aM$", "$5$salt$hash"] {
            #expect(!BootstrapPasswords.matches("alpine", hash: hash), "\(hash)")
        }
    }

    @Test func theAccountsWithTheDefaultPasswordAreNamed() throws {
        #expect(try PasswordFixture(root: PasswordFixture.shipped, mobile: PasswordFixture.alpine).defaults() == [.root, .mobile])
        #expect(try PasswordFixture(root: PasswordFixture.changed, mobile: PasswordFixture.shipped).defaults() == [.mobile])
        #expect(try PasswordFixture(root: "*", mobile: PasswordFixture.changed).defaults() == [])
    }

    @Test func aBootstrapWithNoPasswordFileHasNoDefault() throws {
        #expect(try PasswordFixture().defaults() == [])
    }

    @Test func aNewPasswordReachesPwOnItsStandardInputAlone() throws {
        let fixture = try PasswordFixture(root: PasswordFixture.shipped, mobile: PasswordFixture.shipped)
        try fixture.installPw(writing: PasswordFixture.changed)
        #expect(fixture.run(.changePassword(accounts: [.root, .mobile], password: "Correct-horse-9")) == 0)
        #expect(fixture.pwLog == "usermod root -h 0 Correct-horse-9\nusermod mobile -h 0 Correct-horse-9\n")
        #expect(fixture.events.last == .phase(.completed))
        #expect(!fixture.events.contains { $0.description.contains("Correct-horse-9") })
        #expect(fixture.defaults() == [])
    }

    /// `pw` finds an account in the databases alone. A base system 5.3.1
    /// installed has none.
    @Test func theDatabasesPwReadsAreMadeFirst() throws {
        let fixture = try PasswordFixture(root: PasswordFixture.changed, mobile: PasswordFixture.shipped)
        try fixture.installPw(writing: PasswordFixture.changed)
        let tool = fixture.root + "/usr/sbin/pwd_mkdb"
        try "#!/bin/sh\necho \"pwd_mkdb $*\" >> usr/sbin/pw.log\ntouch etc/pwd.db etc/spwd.db\n"
            .write(toFile: tool, atomically: true, encoding: .utf8)
        chmod(tool, 0o755)
        #expect(fixture.run(.changePassword(accounts: [.mobile], password: "Correct-horse-9")) == 0)
        #expect(fixture.pwLog == "pwd_mkdb -p /etc/master.passwd\nusermod mobile -h 0 Correct-horse-9\n")
    }

    @Test func anAccountPwRefusesIsNamedAndTheOtherIsChanged() throws {
        let fixture = try PasswordFixture(root: PasswordFixture.shipped, mobile: PasswordFixture.shipped)
        try fixture.installPw(writing: PasswordFixture.changed, refusing: "root")
        #expect(fixture.run(.changePassword(accounts: [.root, .mobile], password: "Correct-horse-9")) == 1)
        #expect(fixture.events.last == .failure(.passwordNotChanged(
            accounts: [.root],
            detail: "pw: no such user: pw exited with status 67"
        )))
        #expect(fixture.defaults() == [.root])
    }

    @Test func onlyTheDefaultPasswordIsReplaced() throws {
        for hash in [PasswordFixture.changed, "*", "", "$5$salt$hash"] {
            let fixture = try PasswordFixture(root: hash, mobile: PasswordFixture.shipped)
            try fixture.installPw(writing: PasswordFixture.alpine)
            #expect(fixture.run(.changePassword(accounts: [.root], password: "Another-horse-9")) == 1, "\(hash)")
            #expect(fixture.events.last == .failure(.passwordNotChanged(
                accounts: [.root],
                detail: "the current password is not the default one"
            )))
            #expect(fixture.pwLog == "", "pw ran for \(hash)")
        }
    }

    @Test func anAccountChangedSinceTheAlertIsLeftAndTheOtherIsChanged() throws {
        let fixture = try PasswordFixture(root: PasswordFixture.changed, mobile: PasswordFixture.shipped)
        try fixture.installPw(writing: PasswordFixture.changed)
        #expect(fixture.run(.changePassword(accounts: [.root, .mobile], password: "Correct-horse-9")) == 1)
        #expect(fixture.pwLog == "usermod mobile -h 0 Correct-horse-9\n")
        #expect(fixture.defaults() == [])
    }

    @Test func aPwThatChangedNothingIsAFailure() throws {
        let fixture = try PasswordFixture(root: PasswordFixture.shipped, mobile: PasswordFixture.shipped)
        try fixture.installPw(writing: PasswordFixture.alpine)
        #expect(fixture.run(.changePassword(accounts: [.mobile], password: "Correct-horse-9")) == 1)
        #expect(!fixture.events.contains(.phase(.completed)))
    }

    @Test func aBootstrapWithoutPwIsAFailure() throws {
        let fixture = try PasswordFixture(root: PasswordFixture.shipped, mobile: PasswordFixture.shipped)
        #expect(fixture.run(.changePassword(accounts: [.mobile], password: "Correct-horse-9")) == 1)
        #expect(fixture.defaults() == [.root, .mobile])
    }
}
