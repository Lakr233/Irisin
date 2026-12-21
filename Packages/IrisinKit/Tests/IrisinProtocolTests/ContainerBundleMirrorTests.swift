import Darwin
import Foundation
@testable import IrisinProtocol
import XCTest

/// Whole-bundle container mirror verification for Irisin's own app.
/// The harness cannot chown files to root, so tests inject `trustedOwner: getuid()`
/// for positive cases and `trustedOwner: 0` (when running unprivileged) to test
/// owner mismatch, matching the pattern in `ExecutableAdmissionTests`.
final class ContainerBundleMirrorTests: XCTestCase {
    private var scratch = ""
    private var installRoot = ""
    private var containerAppsRoot = ""
    private let validUUID = "A1B2C3D4-E5F6-4789-ABCD-0123456789EF"

    override func setUpWithError() throws {
        let base = URL(fileURLWithPath: ProcessPath.canonical(NSTemporaryDirectory())!)
        let dir = base.appendingPathComponent("mirror-\(UUID().uuidString)")
        scratch = dir.path
        installRoot = dir.appendingPathComponent("jb").path
        containerAppsRoot = dir.appendingPathComponent("containers").path
        for path in [scratch, installRoot, installRoot + "/Applications", containerAppsRoot] {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            XCTAssertEqual(chmod(path, 0o755), 0)
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: scratch)
    }

    private func makeVerifier(trustedOwner: uid_t = getuid()) -> ContainerBundleMirror {
        ContainerBundleMirror(
            installRoot: installRoot,
            clientPaths: IrisinWire.clientPaths,
            containerAppsRoot: containerAppsRoot,
            trustedOwner: trustedOwner
        )
    }

    /// Populates a realistic app bundle with an executable spanning multiple
    /// 64 KiB SHA-256 chunks, nested framework files, and a valid internal
    /// relative symlink.
    private func populateBundle(at bundlePath: String) throws {
        let fm = FileManager.default
        let dirs = [
            bundlePath,
            bundlePath + "/Frameworks",
            bundlePath + "/Frameworks/Sample.framework",
            bundlePath + "/Frameworks/Sample.framework/Versions",
            bundlePath + "/Frameworks/Sample.framework/Versions/A",
        ]
        for dir in dirs {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            XCTAssertEqual(chmod(dir, 0o755), 0)
        }

        // > 64 KiB to exercise chunked streaming SHA-256.
        let executablePayload = Data((0 ..< (140 * 1024)).map { UInt8($0 & 0xFF) })
        let executablePath = bundlePath + "/irisin"
        XCTAssertTrue(fm.createFile(atPath: executablePath, contents: executablePayload))
        XCTAssertEqual(chmod(executablePath, 0o755), 0)

        let infoPlist = bundlePath + "/Info.plist"
        XCTAssertTrue(fm.createFile(atPath: infoPlist, contents: Data("plist-v1".utf8)))
        XCTAssertEqual(chmod(infoPlist, 0o644), 0)

        let frameworkBinary = bundlePath + "/Frameworks/Sample.framework/Versions/A/Sample"
        XCTAssertTrue(fm.createFile(atPath: frameworkBinary, contents: Data("framework-binary-content".utf8)))
        XCTAssertEqual(chmod(frameworkBinary, 0o755), 0)

        let currentLink = bundlePath + "/Frameworks/Sample.framework/Versions/Current"
        XCTAssertEqual(symlink("A", currentLink), 0)
        _ = lchmod(currentLink, 0o755)

        let binaryLink = bundlePath + "/Frameworks/Sample.framework/Sample"
        XCTAssertEqual(symlink("Versions/Current/Sample", binaryLink), 0)
        _ = lchmod(binaryLink, 0o755)
    }

    private func setupMirroredPair(uuid: String? = nil) throws -> (
        installedBundle: String,
        installedExecutable: String,
        containerBundle: String,
        containerExecutable: String
    ) {
        let id = uuid ?? validUUID
        let installedBundle = installRoot + "/Applications/irisin.app"
        let uuidDir = containerAppsRoot + "/" + id
        let containerBundle = uuidDir + "/irisin.app"
        try FileManager.default.createDirectory(atPath: uuidDir, withIntermediateDirectories: true)
        XCTAssertEqual(chmod(uuidDir, 0o755), 0)
        try populateBundle(at: installedBundle)
        try populateBundle(at: containerBundle)
        return (installedBundle, installedBundle + "/irisin", containerBundle, containerBundle + "/irisin")
    }

    /// Bumps mtime by +2 seconds so metadata snapshot visibly changes even if
    /// an overwrite lands in the same filesystem timestamp tick.
    private func bumpMtime(of path: String, seconds: Int = 2) {
        var st = stat()
        guard lstat(path, &st) == 0 else { return }
        var times = [
            timespec(tv_sec: st.st_atimespec.tv_sec, tv_nsec: st.st_atimespec.tv_nsec),
            timespec(tv_sec: st.st_mtimespec.tv_sec + seconds, tv_nsec: st.st_mtimespec.tv_nsec),
        ]
        _ = utimensat(AT_FDCWD, path, &times, AT_SYMLINK_NOFOLLOW)
    }

    func testFastPathInstalledPathSucceedsWithoutHashing() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()
        XCTAssertTrue(verifier.admitsClient(pair.installedExecutable))
        XCTAssertEqual(verifier.hashPassCount, 0)
    }

    func testValidMirrorCopySucceedsAndReusesMetadataCache() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()

        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 1)

        // Subsequent verification with unchanged metadata reuses cached result.
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 1)

        // Also works through admitsClient when fast path misses.
        XCTAssertTrue(verifier.admitsClient(pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 1)

        // Changing mtime invalidates cache and forces a re-hash; still passes because content is identical.
        bumpMtime(of: pair.containerBundle + "/Info.plist")
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 2)
    }

    func testModifiedMainExecutableIsRejected() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 1)

        // Same-size 1-byte tamper in the container main executable.
        var tampered = try Data(contentsOf: URL(fileURLWithPath: pair.containerExecutable))
        tampered[tampered.count / 2] ^= 0xFF
        try tampered.write(to: URL(fileURLWithPath: pair.containerExecutable))
        XCTAssertEqual(chmod(pair.containerExecutable, 0o755), 0)
        bumpMtime(of: pair.containerExecutable)

        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 2)

        // Different-size tamper is rejected structurally before re-hashing.
        try Data("shorter".utf8).write(to: URL(fileURLWithPath: pair.containerExecutable))
        XCTAssertEqual(chmod(pair.containerExecutable, 0o755), 0)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
    }

    func testModifiedFileUnderFrameworksIsRejected() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 1)

        let target = pair.containerBundle + "/Frameworks/Sample.framework/Versions/A/Sample"
        // Same-size substitution inside Frameworks/.
        try Data("framework-binary-TAMPER!".utf8).write(to: URL(fileURLWithPath: target))
        XCTAssertEqual(chmod(target, 0o755), 0)
        bumpMtime(of: target)

        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(verifier.hashPassCount, 2)
    }

    func testExtraUnexpectedFileInContainerBundleIsRejected() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        let extra = pair.containerBundle + "/Frameworks/Injected.dylib"
        XCTAssertTrue(FileManager.default.createFile(atPath: extra, contents: Data("evil".utf8)))
        XCTAssertEqual(chmod(extra, 0o755), 0)

        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
    }

    func testMissingFileInContainerBundleIsRejected() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        try FileManager.default.removeItem(atPath: pair.containerBundle + "/Info.plist")
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
    }

    func testWrongOwnerAndWritableModesAreRejected() throws {
        let pair = try setupMirroredPair()

        // Non-matching owner (simulates uid 33/501 container when daemon requires uid 0).
        let nonMatchingOwner: uid_t = getuid() == 0 ? 501 : 0
        let wrongOwnerVerifier = makeVerifier(trustedOwner: nonMatchingOwner)
        XCTAssertFalse(wrongOwnerVerifier.verify(clientPath: pair.containerExecutable))
        XCTAssertFalse(wrongOwnerVerifier.admitsClient(pair.installedExecutable))

        let verifier = makeVerifier()
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // Group-writable container main executable.
        XCTAssertEqual(chmod(pair.containerExecutable, 0o775), 0)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(chmod(pair.containerExecutable, 0o755), 0)
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // World-writable nested file under Frameworks/.
        let nested = pair.containerBundle + "/Frameworks/Sample.framework/Versions/A/Sample"
        XCTAssertEqual(chmod(nested, 0o757), 0)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(chmod(nested, 0o755), 0)
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // Group-writable container .app root directory.
        XCTAssertEqual(chmod(pair.containerBundle, 0o775), 0)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(chmod(pair.containerBundle, 0o755), 0)
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // Group-writable installed bundle entry is also rejected.
        let installedInfo = pair.installedBundle + "/Info.plist"
        XCTAssertEqual(chmod(installedInfo, 0o664), 0)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        XCTAssertEqual(chmod(installedInfo, 0o644), 0)
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // Non-executable main binary.
        XCTAssertEqual(chmod(pair.containerExecutable, 0o644), 0)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
    }

    func testInvalidUUIDAndPathTraversalAreRejected() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()

        // UUID validation unit cases.
        XCTAssertTrue(ContainerBundleMirror.isValidUUID(validUUID))
        XCTAssertTrue(ContainerBundleMirror.isValidUUID(validUUID.lowercased()))
        XCTAssertFalse(ContainerBundleMirror.isValidUUID("not-a-uuid"))
        XCTAssertFalse(ContainerBundleMirror.isValidUUID(".jbroot-0123456789ABCDEF"))
        XCTAssertFalse(ContainerBundleMirror.isValidUUID("A1B2C3D4-E5F6-4789-ABCD-0123456789EG")) // non-hex 'G'
        XCTAssertFalse(ContainerBundleMirror.isValidUUID("A1B2C3D4E5F6-4789-ABCD-0123456789EF")) // missing hyphen
        XCTAssertFalse(ContainerBundleMirror.isValidUUID("A1B2C3D4-E5F6-4789-ABCD-0123456789EF0")) // too long

        // Invalid UUID directory containing an otherwise identical bundle.
        let badDir = containerAppsRoot + "/not-a-valid-uuid/irisin.app"
        try FileManager.default.createDirectory(
            atPath: containerAppsRoot + "/not-a-valid-uuid",
            withIntermediateDirectories: true
        )
        try populateBundle(at: badDir)
        XCTAssertFalse(verifier.verify(clientPath: badDir + "/irisin"))

        // Path traversal resolving into a valid container bundle is still rejected.
        let traversal1 = containerAppsRoot + "/not-a-valid-uuid/../" + validUUID + "/irisin.app/irisin"
        XCTAssertFalse(verifier.verify(clientPath: traversal1))
        let traversal2 = containerAppsRoot + "/" + validUUID + "/irisin.app/../../" + validUUID + "/irisin.app/irisin"
        XCTAssertFalse(verifier.verify(clientPath: traversal2))

        // Symlinked UUID alias pointing to a valid UUID directory is rejected.
        let aliasUUID = "11111111-2222-3333-4444-555555555555"
        XCTAssertEqual(symlink(containerAppsRoot + "/" + validUUID, containerAppsRoot + "/" + aliasUUID), 0)
        XCTAssertFalse(verifier.verify(clientPath: containerAppsRoot + "/" + aliasUUID + "/irisin.app/irisin"))

        // Wrong bundle name or executable name.
        let wrongBundle = containerAppsRoot + "/" + validUUID + "/other.app"
        try populateBundle(at: wrongBundle)
        XCTAssertFalse(verifier.verify(clientPath: wrongBundle + "/irisin"))

        // NUL byte in path.
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable + "\u{0}"))
    }

    func testSymlinkEscapesAbsoluteTargetsAndSpecialFilesAreRejected() throws {
        let pair = try setupMirroredPair()
        let verifier = makeVerifier()
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // Mismatched symlink target in container.
        let containerLink = pair.containerBundle + "/Frameworks/Sample.framework/Versions/Current"
        try FileManager.default.removeItem(atPath: containerLink)
        XCTAssertEqual(symlink("B", containerLink), 0)
        _ = lchmod(containerLink, 0o755)
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))

        // Restore valid symlink.
        try FileManager.default.removeItem(atPath: containerLink)
        XCTAssertEqual(symlink("A", containerLink), 0)
        _ = lchmod(containerLink, 0o755)
        XCTAssertTrue(verifier.verify(clientPath: pair.containerExecutable))

        // Absolute symlink on BOTH sides must still be rejected.
        for bundle in [pair.installedBundle, pair.containerBundle] {
            let absLink = bundle + "/abslink"
            XCTAssertEqual(symlink("/etc/hosts", absLink), 0)
            _ = lchmod(absLink, 0o755)
        }
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        for bundle in [pair.installedBundle, pair.containerBundle] {
            try FileManager.default.removeItem(atPath: bundle + "/abslink")
        }

        // Relative symlink escaping bundle via `..` on BOTH sides must be rejected.
        for bundle in [pair.installedBundle, pair.containerBundle] {
            let escLink = bundle + "/Frameworks/escape"
            XCTAssertEqual(symlink("../../outside", escLink), 0)
            _ = lchmod(escLink, 0o755)
        }
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
        for bundle in [pair.installedBundle, pair.containerBundle] {
            try FileManager.default.removeItem(atPath: bundle + "/Frameworks/escape")
        }

        // Special file (FIFO) on BOTH sides must be rejected.
        for bundle in [pair.installedBundle, pair.containerBundle] {
            XCTAssertEqual(mkfifo(bundle + "/pipe", 0o644), 0)
        }
        XCTAssertFalse(verifier.verify(clientPath: pair.containerExecutable))
    }

    func testContainerPathIsNotMistakenForRoothideRoot() {
        let path = "/private/var/containers/Bundle/Application/\(validUUID)/irisin.app"
        XCTAssertNil(RoothideRoot.root(ofPath: path))
    }
}
