@testable import IrisinClient
import IrisinProtocol
import XCTest

final class DaemonLinkTests: XCTestCase {
    /// On the Mac nothing registers the Mach service, so every lookup misses:
    /// exactly the shape of a build with no daemon.
    func testFallsBackToLocalAfterGrace() async throws {
        let link = DaemonLink(daemonIsInstalled: false, grace: 0.2)
        XCTAssertNil(link.backend)
        // The first miss starts the clock and still throws.
        do {
            _ = try await link.hello()
            XCTFail("the first miss must not bind anything")
        } catch {}
        XCTAssertNil(link.backend)
        try await Task.sleep(nanoseconds: 300_000_000)
        let backend = try await link.hello()
        XCTAssertEqual(backend, .local)
        XCTAssertFalse(backend.isPrivileged)
        XCTAssertEqual(backend.installRoot, "")
        // Bound for good: a job is refused rather than sent nowhere.
        do {
            _ = try await link.run(.respring)
            XCTFail("a local backend must refuse jobs")
        } catch let failure as IrisinFailure {
            XCTAssertEqual(failure.code, .notPermitted)
        }
    }

    func testInstalledDaemonNeverFallsBack() async throws {
        let link = DaemonLink(daemonIsInstalled: true, grace: 0)
        for _ in 0 ..< 3 {
            do {
                _ = try await link.hello()
                XCTFail("must keep waiting for a daemon that is installed")
            } catch {}
        }
        XCTAssertNil(link.backend)
    }

    func testDaemonInstallationLooksBesideApplications() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("irisin-link-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = root.appendingPathComponent("Applications/irisin.app")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        XCTAssertFalse(DaemonLink.daemonIsInstalled(besideBundleAt: bundle))
        let daemon = root.appendingPathComponent("usr/libexec/irisind")
        try FileManager.default.createDirectory(at: daemon.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: daemon)
        XCTAssertTrue(DaemonLink.daemonIsInstalled(besideBundleAt: bundle))
        XCTAssertFalse(DaemonLink.daemonIsInstalled(besideBundleAt: URL(fileURLWithPath: "/tmp/Bundle/Application/x/irisin.app")))
    }

    func testDaemonInstallationContainerFallbackRequiresTrustedOwnerValidUUIDAndDaemon() throws {
        let scratch = try URL(fileURLWithPath: XCTUnwrap(ProcessPath.canonical(NSTemporaryDirectory())))
            .appendingPathComponent("irisin-container-link-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: scratch) }

        let containers = scratch.appendingPathComponent("containers")
        let fallbackRoot = scratch.appendingPathComponent("jb")
        let uuid = "A1B2C3D4-E5F6-4789-ABCD-0123456789EF"
        let bundle = containers.appendingPathComponent("\(uuid)/irisin.app")
        let executable = bundle.appendingPathComponent("irisin")
        let daemon = fallbackRoot.appendingPathComponent("usr/libexec/irisind")

        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: daemon.deletingLastPathComponent(), withIntermediateDirectories: true)
        XCTAssertEqual(chmod(bundle.path, 0o755), 0)
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        XCTAssertEqual(chmod(executable.path, 0o755), 0)

        // Daemon missing -> false.
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: bundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))

        // Create daemon binary -> valid root-owned container mirror returns true.
        try Data().write(to: daemon)
        XCTAssertTrue(DaemonLink.daemonIsInstalled(
            besideBundleAt: bundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))

        // Wrong owner (e.g. TrollStore/mobile container when expecting root uid 0) -> false.
        let otherOwner: uid_t = getuid() == 0 ? 501 : 0
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: bundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: otherOwner
        ))

        // Group-writable or world-writable executable -> false.
        XCTAssertEqual(chmod(executable.path, 0o775), 0)
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: bundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))
        XCTAssertEqual(chmod(executable.path, 0o757), 0)
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: bundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))
        XCTAssertEqual(chmod(executable.path, 0o755), 0)

        // Group-writable bundle directory -> false.
        XCTAssertEqual(chmod(bundle.path, 0o775), 0)
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: bundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))
        XCTAssertEqual(chmod(bundle.path, 0o755), 0)

        // Invalid UUID directory -> false.
        let badUUIDBundle = containers.appendingPathComponent("not-a-uuid/irisin.app")
        try FileManager.default.createDirectory(at: badUUIDBundle, withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: badUUIDBundle.appendingPathComponent("irisin"))
        XCTAssertEqual(chmod(badUUIDBundle.appendingPathComponent("irisin").path, 0o755), 0)
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: badUUIDBundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))

        // Path traversal -> false.
        let traversalBundle = URL(fileURLWithPath: containers.path + "/not-a-uuid/../\(uuid)/irisin.app")
        XCTAssertFalse(DaemonLink.daemonIsInstalled(
            besideBundleAt: traversalBundle,
            containerAppsRoot: containers.path,
            fallbackInstallRoot: fallbackRoot.path,
            trustedOwner: getuid()
        ))
    }

    /// Events arrive framed; a bare line, which no helper of this protocol
    /// writes but a hand on the pipe might, is output rather than noise.
    func testTranscriptReadsToEOFAndFindsStatus() async {
        var descriptors: [Int32] = [-1, -1]
        XCTAssertEqual(pipe(&descriptors), 0)
        let transcript = JobTranscript(identifier: 7, descriptor: descriptors[0])
        let payload = [
            InstallerOutput.encode(.phase(.applying)),
            InstallerOutput.encode(.package(.unpacking, identity: "a.b", version: "1")),
            "bare line",
            InstallerOutput.encode(.progress(completed: 1, total: 1)),
            InstallerOutput.encode(.exit(3)),
        ].joined(separator: "\n") + "\n"
        payload.withCString { _ = write(descriptors[1], $0, strlen($0)) }
        close(descriptors[1])
        let collector = Collector()
        let status = await transcript.collect { event in collector.append(event) }
        XCTAssertEqual(status, 3)
        XCTAssertEqual(collector.events, [
            .phase(.applying),
            .package(.unpacking, identity: "a.b", version: "1"),
            .output("bare line"),
            .progress(completed: 1, total: 1),
        ])
    }

    /// A helper that died mid-job never announces a status.
    func testTranscriptWithoutExitReportsNone() async {
        var descriptors: [Int32] = [-1, -1]
        XCTAssertEqual(pipe(&descriptors), 0)
        let transcript = JobTranscript(identifier: 8, descriptor: descriptors[0])
        let payload = InstallerOutput.encode(.failure(.invalidJob)) + "\n"
        payload.withCString { _ = write(descriptors[1], $0, strlen($0)) }
        close(descriptors[1])
        let collector = Collector()
        let status = await transcript.collect { event in collector.append(event) }
        XCTAssertNil(status)
        XCTAssertEqual(collector.events, [.failure(.invalidJob)])
    }
}

private final class Collector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [InstallerEvent] = []
    var events: [InstallerEvent] {
        lock.lock(); defer { lock.unlock() }; return storage
    }

    func append(_ event: InstallerEvent) {
        lock.lock(); storage.append(event); lock.unlock()
    }
}

/// Irisin inside another app: no daemon is looked for, and a job runs in
/// this process against the directory it was given.
final class ContainedLinkTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        root = try XCTUnwrap(ProcessPath.canonical(NSTemporaryDirectory())) + "/irisin-contained-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(atPath: root)
    }

    func testIsBoundWithoutAHandshakeAndRunsHere() async throws {
        let link = DaemonLink(installer: .contained(installRoot: root))
        XCTAssertEqual(link.backend, .contained(installRoot: root))
        XCTAssertEqual(link.backend?.canInstall, true)
        XCTAssertEqual(link.backend?.isPrivileged, false)
        let transcript = try await link.run(.transaction(.init(
            install: [],
            remove: ["missing.package"],
            statusDigest: "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )))
        var events: [InstallerEvent] = []
        for await event in transcript.events {
            events.append(event)
        }
        guard case let .started(started)? = events.first else {
            return XCTFail("a transcript opens with the start: \(events)")
        }
        XCTAssertEqual(started.installRoot, root)
        guard case .exit? = events.last else {
            return XCTFail("a transcript ends with the exit status: \(events)")
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: root + "/Library/dpkg/lock"))
    }

    func testAJobThatLeavesTheRootIsRefused() async throws {
        let link = DaemonLink(installer: .contained(installRoot: root))
        let status = try await link.run(.respring).collect { _ in }
        XCTAssertEqual(status, 64)
    }

    func testPreparingRecordsThisSystemAndFollowsIt() throws {
        let installer = InProcessInstaller.contained(installRoot: root)
        let file = root + "/Library/dpkg/status"
        try installer.prepare(firmware: "16.1", architecture: "iphoneos-arm64e-lite")
        let first = try String(contentsOfFile: file, encoding: .utf8)
        XCTAssertTrue(first.contains("Version: 16.1\n"))
        let other = "Package: example\nStatus: install ok installed\nArchitecture: all\nVersion: 1\n"
        try (first + "\n" + other).write(toFile: file, atomically: true, encoding: .utf8)
        try installer.prepare(firmware: "16.2", architecture: "iphoneos-arm64e-lite")
        let second = try String(contentsOfFile: file, encoding: .utf8)
        XCTAssertTrue(second.contains("Version: 16.2\n"))
        XCTAssertFalse(second.contains("Version: 16.1\n"))
        XCTAssertTrue(second.hasSuffix(other))
        XCTAssertEqual(second.components(separatedBy: "Package: firmware").count, 2)
    }

    func testAStatusFileThatDoesNotReadIsNotReplaced() throws {
        let installer = InProcessInstaller.contained(installRoot: root)
        let file = URL(fileURLWithPath: root + "/Library/dpkg/status")
        try installer.prepare(firmware: "16.1", architecture: "iphoneos-arm64e-lite")
        let unreadable = Data([0x50, 0xFF, 0xFE, 0x0A])
        try unreadable.write(to: file)
        XCTAssertThrowsError(try installer.prepare(firmware: "16.2", architecture: "iphoneos-arm64e-lite"))
        XCTAssertEqual(try Data(contentsOf: file), unreadable)
    }
}
