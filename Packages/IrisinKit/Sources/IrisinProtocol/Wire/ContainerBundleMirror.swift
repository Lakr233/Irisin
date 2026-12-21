import CommonCrypto
import Darwin
import Foundation

/// Verifies whether a container-hosted copy of Irisin's own app bundle is an
/// exact, root-owned mirror of the canonical bundle installed under the
/// bootstrap root.
///
/// On standard rootless and RootHide layouts, the app runs directly from
/// `<installRoot>/Applications/irisin.app/irisin` and hits the fast path in
/// `PeerAuthenticator` without ever invoking this verifier. On environments
/// where the system installer copies `<installRoot>/Applications/irisin.app`
/// verbatim into `<containerAppsRoot>/<UUID>/irisin.app`, this verifier admits
/// the container executable only after proving whole-bundle equivalence:
///
/// - the path strictly matches `<containerAppsRoot>/<UUID>/<bundle>/<exec>`
///   with a valid 36-character RFC 4122 UUID component and no traversal;
/// - the canonical installed bundle exists and its executable is a regular,
///   owner-executable file owned by `trustedOwner` with no group/world write
///   bits;
/// - every entry (root `.app` directory, subdirectories, regular files, and
///   symlinks) in both bundles is walked with `lstat` (never following
///   symlinks), owned by `trustedOwner`, and non-group/world-writable;
/// - no special file types (FIFO, socket, device) exist on either side;
/// - both bundles have the exact same set of relative paths, entry types,
///   non-escaping relative symlink targets, regular file sizes, and streaming
///   SHA-256 digests.
///
/// Verified metadata snapshots are cached in-process by
/// `(installedBundlePath, containerBundlePath)` so repeated connections reuse
/// the digest result while any tree metadata change invalidates and re-hashes.
public final class ContainerBundleMirror: @unchecked Sendable {
    public static let defaultContainerAppsRoot = "/private/var/containers/Bundle/Application"

    public struct ContainerBundleMatch: Equatable, Sendable {
        public let bundlePath: String
        public let executablePath: String
    }

    private struct ClientSpec: Sendable {
        let relativeExecutablePath: String
        let relativeBundlePath: String
        let bundleName: String
        let executableName: String
    }

    private struct CacheKey: Hashable {
        let installedBundlePath: String
        let containerBundlePath: String
    }

    private struct EntryMetadata: Equatable {
        enum Kind: Equatable {
            case directory
            case regularFile(size: Int64)
            case symlink(target: String)
        }

        let relativePath: String
        let dev: dev_t
        let ino: ino_t
        let mode: mode_t
        let mtimeSec: Int
        let mtimeNsec: Int
        let kind: Kind
    }

    private struct CachedVerification {
        let installed: [EntryMetadata]
        let container: [EntryMetadata]
    }

    private static let maximumWalkDepth = 64
    private static let hashChunkSize = 64 * 1024
    private static let maximumCacheEntries = 16

    public let installRoot: String
    public let containerAppsRoot: String
    public let trustedOwner: uid_t

    private let specs: [ClientSpec]
    private let installedClientPaths: [String]
    private let cacheLock = NSLock()
    private var cache: [CacheKey: CachedVerification] = [:]
    private var _hashPassCount = 0

    /// Number of full-bundle SHA-256 verification passes performed.
    var hashPassCount: Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return _hashPassCount
    }

    public init(
        installRoot: String,
        clientPaths: [String] = IrisinWire.clientPaths,
        containerAppsRoot: String = ContainerBundleMirror.defaultContainerAppsRoot,
        trustedOwner: uid_t = 0
    ) {
        let normalizedRoot = installRoot.hasSuffix("/") ? String(installRoot.dropLast()) : installRoot
        self.installRoot = normalizedRoot
        self.containerAppsRoot = containerAppsRoot
        self.trustedOwner = trustedOwner
        specs = Self.parseSpecs(clientPaths)
        installedClientPaths = clientPaths.compactMap { ProcessPath.canonical(normalizedRoot + $0) }
    }

    /// Admits Irisin's own app via the fast path (exact canonical installed
    /// path) or, when that misses, via whole-bundle container mirror
    /// verification.
    public func admitsClient(_ clientPath: String) -> Bool {
        guard !Self.hasUnsafePathStructure(clientPath) else { return false }
        if let canonical = ProcessPath.canonical(clientPath),
           installedClientPaths.contains(canonical),
           Self.isTrustedExecutable(canonical, trustedOwner: trustedOwner)
        {
            return true
        }
        return verify(clientPath: clientPath)
    }

    /// Verifies that `clientPath` is an exact, trusted container mirror of one
    /// of the configured installed client bundles.
    public func verify(clientPath: String) -> Bool {
        guard let matched = matchContainerClient(clientPath) else { return false }
        let key = CacheKey(
            installedBundlePath: matched.installedBundlePath,
            containerBundlePath: matched.containerBundlePath
        )

        guard Self.isTrustedExecutable(matched.installedExecutablePath, trustedOwner: trustedOwner),
              Self.isTrustedExecutable(matched.containerExecutablePath, trustedOwner: trustedOwner),
              let installedSnapshot = Self.walkBundle(
                  at: matched.installedBundlePath,
                  trustedOwner: trustedOwner
              ),
              let containerSnapshot = Self.walkBundle(
                  at: matched.containerBundlePath,
                  trustedOwner: trustedOwner
              ),
              Self.snapshotsMatchStructure(installedSnapshot, containerSnapshot)
        else {
            invalidateCache(for: key)
            return false
        }

        cacheLock.lock()
        let cached = cache[key]
        cacheLock.unlock()
        if let cached, cached.installed == installedSnapshot, cached.container == containerSnapshot {
            return true
        }

        invalidateCache(for: key)

        cacheLock.lock()
        _hashPassCount += 1
        cacheLock.unlock()

        var buffer = [UInt8](repeating: 0, count: Self.hashChunkSize)
        for (installedEntry, containerEntry) in zip(installedSnapshot, containerSnapshot) {
            guard case let .regularFile(size) = installedEntry.kind else { continue }
            let installedFile = matched.installedBundlePath + "/" + installedEntry.relativePath
            let containerFile = matched.containerBundlePath + "/" + containerEntry.relativePath
            guard let installedDigest = Self.sha256(
                ofFileAt: installedFile,
                expected: installedEntry,
                expectedSize: size,
                trustedOwner: trustedOwner,
                buffer: &buffer
            ),
                let containerDigest = Self.sha256(
                    ofFileAt: containerFile,
                    expected: containerEntry,
                    expectedSize: size,
                    trustedOwner: trustedOwner,
                    buffer: &buffer
                ),
                installedDigest == containerDigest
            else {
                return false
            }
        }

        cacheLock.lock()
        if cache.count >= Self.maximumCacheEntries {
            cache.removeAll()
        }
        cache[key] = CachedVerification(installed: installedSnapshot, container: containerSnapshot)
        cacheLock.unlock()
        return true
    }

    // MARK: - Path & Metadata Helpers

    /// Regular, owner-executable file owned by `trustedOwner` and writable by
    /// nobody else, checked with `lstat` so a symlink is never followed.
    public static func isTrustedExecutable(_ path: String, trustedOwner: uid_t = 0) -> Bool {
        var metadata = stat()
        guard lstat(path, &metadata) == 0 else { return false }
        return metadata.st_uid == trustedOwner
            && metadata.st_mode & S_IFMT == S_IFREG
            && metadata.st_mode & S_IXUSR != 0
            && metadata.st_mode & (S_IWGRP | S_IWOTH) == 0
    }

    /// Real directory owned by `trustedOwner` and writable by nobody else.
    public static func isTrustedDirectory(_ path: String, trustedOwner: uid_t = 0) -> Bool {
        var metadata = stat()
        guard lstat(path, &metadata) == 0 else { return false }
        return metadata.st_uid == trustedOwner
            && metadata.st_mode & S_IFMT == S_IFDIR
            && metadata.st_mode & (S_IWGRP | S_IWOTH) == 0
    }

    /// Strict 36-character RFC 4122 UUID component (8-4-4-4-12 ASCII hex, no
    /// path separators).
    public static func isValidUUID(_ component: String) -> Bool {
        let bytes = Array(component.utf8)
        guard bytes.count == 36 else { return false }
        for (index, byte) in bytes.enumerated() {
            switch index {
            case 8, 13, 18, 23:
                guard byte == 0x2D else { return false }
            default:
                let isDigit = byte >= 0x30 && byte <= 0x39
                let isUpper = byte >= 0x41 && byte <= 0x46
                let isLower = byte >= 0x61 && byte <= 0x66
                guard isDigit || isUpper || isLower else { return false }
            }
        }
        return true
    }

    /// Matches a bundle path against `<containerAppsRoot>/<UUID>/<bundleName>`
    /// for any configured client path in `clientPaths`, returning canonical
    /// bundle and executable paths.
    public static func matchingContainerBundle(
        _ bundlePath: String,
        clientPaths: [String] = IrisinWire.clientPaths,
        containerAppsRoot: String = defaultContainerAppsRoot
    ) -> ContainerBundleMatch? {
        guard !hasUnsafePathStructure(bundlePath),
              let canonicalRoot = ProcessPath.canonical(containerAppsRoot),
              let canonicalBundle = ProcessPath.canonical(bundlePath)
        else { return nil }

        let rootParts = pathComponents(canonicalRoot)
        let bundleParts = pathComponents(canonicalBundle)
        let rawParts = pathComponents(bundlePath)
        guard bundleParts.count == rootParts.count + 2,
              rawParts.count >= 2,
              zip(rootParts, bundleParts).allSatisfy({ $0.elementsEqual($1) })
        else { return nil }

        let uuidPart = String(decoding: bundleParts[rootParts.count], as: UTF8.self)
        let bundleNamePart = String(decoding: bundleParts[rootParts.count + 1], as: UTF8.self)
        let rawUUID = String(decoding: rawParts[rawParts.count - 2], as: UTF8.self)
        let rawBundleName = String(decoding: rawParts[rawParts.count - 1], as: UTF8.self)
        guard isValidUUID(uuidPart), rawUUID == uuidPart, rawBundleName == bundleNamePart else { return nil }

        guard let spec = parseSpecs(clientPaths).first(where: { $0.bundleName == bundleNamePart }) else {
            return nil
        }

        let uuidDirectory = canonicalRoot + "/" + uuidPart
        var uuidStat = stat()
        var bundleStat = stat()
        guard lstat(uuidDirectory, &uuidStat) == 0, uuidStat.st_mode & S_IFMT == S_IFDIR,
              lstat(canonicalBundle, &bundleStat) == 0, bundleStat.st_mode & S_IFMT == S_IFDIR
        else { return nil }

        return ContainerBundleMatch(
            bundlePath: canonicalBundle,
            executablePath: canonicalBundle + "/" + spec.executableName
        )
    }

    // MARK: - Private

    private struct MatchedPaths {
        let installedBundlePath: String
        let installedExecutablePath: String
        let containerBundlePath: String
        let containerExecutablePath: String
    }

    private func invalidateCache(for key: CacheKey) {
        cacheLock.lock()
        cache.removeValue(forKey: key)
        cacheLock.unlock()
    }

    private func matchContainerClient(_ clientPath: String) -> MatchedPaths? {
        guard !Self.hasUnsafePathStructure(clientPath),
              let canonicalRoot = ProcessPath.canonical(containerAppsRoot),
              let canonicalClient = ProcessPath.canonical(clientPath)
        else { return nil }

        let rootParts = Self.pathComponents(canonicalRoot)
        let clientParts = Self.pathComponents(canonicalClient)
        let rawParts = Self.pathComponents(clientPath)
        guard clientParts.count == rootParts.count + 3,
              rawParts.count >= 3,
              zip(rootParts, clientParts).allSatisfy({ $0.elementsEqual($1) })
        else { return nil }

        let uuidPart = String(decoding: clientParts[rootParts.count], as: UTF8.self)
        let bundlePart = String(decoding: clientParts[rootParts.count + 1], as: UTF8.self)
        let executablePart = String(decoding: clientParts[rootParts.count + 2], as: UTF8.self)

        let rawUUID = String(decoding: rawParts[rawParts.count - 3], as: UTF8.self)
        let rawBundle = String(decoding: rawParts[rawParts.count - 2], as: UTF8.self)
        let rawExecutable = String(decoding: rawParts[rawParts.count - 1], as: UTF8.self)
        guard Self.isValidUUID(uuidPart),
              rawUUID == uuidPart,
              rawBundle == bundlePart,
              rawExecutable == executablePart
        else { return nil }

        guard let spec = specs.first(where: {
            $0.bundleName == bundlePart && $0.executableName == executablePart
        }) else { return nil }

        let uuidDirectory = canonicalRoot + "/" + uuidPart
        var uuidStat = stat()
        guard lstat(uuidDirectory, &uuidStat) == 0, uuidStat.st_mode & S_IFMT == S_IFDIR else {
            return nil
        }

        let containerBundlePath = uuidDirectory + "/" + bundlePart
        guard let installedBundlePath = ProcessPath.canonical(installRoot + spec.relativeBundlePath),
              let installedExecutablePath = ProcessPath.canonical(installRoot + spec.relativeExecutablePath),
              installedExecutablePath == installedBundlePath + "/" + spec.executableName
        else { return nil }

        return MatchedPaths(
            installedBundlePath: installedBundlePath,
            installedExecutablePath: installedExecutablePath,
            containerBundlePath: containerBundlePath,
            containerExecutablePath: canonicalClient
        )
    }

    private static func parseSpecs(_ clientPaths: [String]) -> [ClientSpec] {
        clientPaths.compactMap { relativePath in
            let parts = pathComponents(relativePath).map { String(decoding: $0, as: UTF8.self) }
            guard parts.count >= 2 else { return nil }
            let executableName = parts[parts.count - 1]
            let bundleName = parts[parts.count - 2]
            guard bundleName.hasSuffix(".app") else { return nil }
            let bundleRelative = "/" + parts.dropLast().joined(separator: "/")
            return ClientSpec(
                relativeExecutablePath: relativePath,
                relativeBundlePath: bundleRelative,
                bundleName: bundleName,
                executableName: executableName
            )
        }
    }

    private static func hasUnsafePathStructure(_ path: String) -> Bool {
        guard !path.isEmpty,
              !path.utf8.contains(0),
              path.utf8.first == 0x2F
        else { return true }
        for component in path.utf8.split(separator: 0x2F) {
            if component.count == 1, component.first == 0x2E {
                return true
            }
            if component.count == 2, component.first == 0x2E, component.last == 0x2E {
                return true
            }
        }
        return false
    }

    private static func pathComponents(_ path: String) -> [Substring.UTF8View] {
        path.utf8.split(separator: 0x2F)
    }

    private static func snapshotsMatchStructure(_ lhs: [EntryMetadata], _ rhs: [EntryMetadata]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for (a, b) in zip(lhs, rhs) {
            guard a.relativePath == b.relativePath, a.kind == b.kind else { return false }
        }
        return true
    }

    private static func walkBundle(at rootPath: String, trustedOwner: uid_t) -> [EntryMetadata]? {
        var rootStat = stat()
        guard lstat(rootPath, &rootStat) == 0,
              rootStat.st_mode & S_IFMT == S_IFDIR,
              rootStat.st_uid == trustedOwner,
              rootStat.st_mode & (S_IWGRP | S_IWOTH) == 0
        else { return nil }

        let rootFD = open(rootPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else { return nil }
        var fdStat = stat()
        guard fstat(rootFD, &fdStat) == 0,
              fdStat.st_dev == rootStat.st_dev,
              fdStat.st_ino == rootStat.st_ino,
              fdStat.st_mode & S_IFMT == S_IFDIR,
              fdStat.st_uid == trustedOwner,
              fdStat.st_mode & (S_IWGRP | S_IWOTH) == 0
        else {
            close(rootFD)
            return nil
        }

        var entries: [EntryMetadata] = [
            EntryMetadata(
                relativePath: "",
                dev: fdStat.st_dev,
                ino: fdStat.st_ino,
                mode: fdStat.st_mode,
                mtimeSec: fdStat.st_mtimespec.tv_sec,
                mtimeNsec: fdStat.st_mtimespec.tv_nsec,
                kind: .directory
            ),
        ]

        guard walkDirectory(
            fd: rootFD,
            dirPath: rootPath,
            relativePrefix: "",
            depth: 0,
            trustedOwner: trustedOwner,
            entries: &entries
        ) else {
            return nil
        }

        entries.sort { $0.relativePath.utf8.lexicographicallyPrecedes($1.relativePath.utf8) }
        return entries
    }

    private static func walkDirectory(
        fd: Int32,
        dirPath: String,
        relativePrefix: String,
        depth: Int,
        trustedOwner: uid_t,
        entries: inout [EntryMetadata]
    ) -> Bool {
        guard depth <= maximumWalkDepth else {
            close(fd)
            return false
        }
        guard let dir = fdopendir(fd) else {
            close(fd)
            return false
        }
        defer { closedir(dir) }

        while true {
            errno = 0
            guard let entry = readdir(dir) else {
                return errno == 0
            }
            guard let name = entryName(entry) else { return false }
            if name == "." || name == ".." { continue }

            let childPath = dirPath + "/" + name
            let childRelative = relativePrefix.isEmpty ? name : relativePrefix + "/" + name

            var st = stat()
            guard lstat(childPath, &st) == 0,
                  st.st_uid == trustedOwner,
                  st.st_mode & (S_IWGRP | S_IWOTH) == 0
            else { return false }

            switch st.st_mode & S_IFMT {
            case S_IFDIR:
                let childFD = open(childPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard childFD >= 0 else { return false }
                var childFDStat = stat()
                guard fstat(childFD, &childFDStat) == 0,
                      childFDStat.st_dev == st.st_dev,
                      childFDStat.st_ino == st.st_ino,
                      childFDStat.st_mode & S_IFMT == S_IFDIR,
                      childFDStat.st_uid == trustedOwner,
                      childFDStat.st_mode & (S_IWGRP | S_IWOTH) == 0
                else {
                    close(childFD)
                    return false
                }
                entries.append(EntryMetadata(
                    relativePath: childRelative,
                    dev: childFDStat.st_dev,
                    ino: childFDStat.st_ino,
                    mode: childFDStat.st_mode,
                    mtimeSec: childFDStat.st_mtimespec.tv_sec,
                    mtimeNsec: childFDStat.st_mtimespec.tv_nsec,
                    kind: .directory
                ))
                guard walkDirectory(
                    fd: childFD,
                    dirPath: childPath,
                    relativePrefix: childRelative,
                    depth: depth + 1,
                    trustedOwner: trustedOwner,
                    entries: &entries
                ) else { return false }

            case S_IFREG:
                guard st.st_size >= 0 else { return false }
                entries.append(EntryMetadata(
                    relativePath: childRelative,
                    dev: st.st_dev,
                    ino: st.st_ino,
                    mode: st.st_mode,
                    mtimeSec: st.st_mtimespec.tv_sec,
                    mtimeNsec: st.st_mtimespec.tv_nsec,
                    kind: .regularFile(size: Int64(st.st_size))
                ))

            case S_IFLNK:
                guard let target = readSymlinkTarget(at: childPath),
                      isSafeRelativeSymlinkTarget(target, atRelativePath: childRelative)
                else { return false }
                entries.append(EntryMetadata(
                    relativePath: childRelative,
                    dev: st.st_dev,
                    ino: st.st_ino,
                    mode: st.st_mode,
                    mtimeSec: st.st_mtimespec.tv_sec,
                    mtimeNsec: st.st_mtimespec.tv_nsec,
                    kind: .symlink(target: target)
                ))

            default:
                // Reject FIFOs, sockets, device nodes, and any other special file types.
                return false
            }
        }
    }

    private static func entryName(_ entry: UnsafeMutablePointer<dirent>) -> String? {
        let length = Int(entry.pointee.d_namlen)
        guard length > 0 else { return nil }
        return withUnsafePointer(to: &entry.pointee.d_name) { ptr in
            ptr.withMemoryRebound(to: UInt8.self, capacity: length) { bytes in
                let slice = UnsafeBufferPointer(start: bytes, count: length)
                guard !slice.contains(0) else { return nil }
                return String(bytes: slice, encoding: .utf8)
            }
        }
    }

    private static func readSymlinkTarget(at path: String) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        let length = path.withCString { cPath in
            buffer.withUnsafeMutableBufferPointer { buf in
                readlink(cPath, buf.baseAddress, buf.count)
            }
        }
        guard length > 0, length < buffer.count else { return nil }
        let bytes = buffer.prefix(length).map { UInt8(bitPattern: $0) }
        guard !bytes.contains(0) else { return nil }
        return String(bytes: bytes, encoding: .utf8)
    }

    static func isSafeRelativeSymlinkTarget(_ target: String, atRelativePath relativePath: String) -> Bool {
        guard !target.isEmpty,
              !target.utf8.contains(0),
              target.utf8.first != 0x2F
        else { return false }

        var depth = relativePath.utf8.split(separator: 0x2F).count - 1
        guard depth >= 0 else { return false }

        for component in target.utf8.split(separator: 0x2F) {
            if component.count == 1, component.first == 0x2E {
                continue
            }
            if component.count == 2, component.first == 0x2E, component.last == 0x2E {
                if depth == 0 {
                    return false
                }
                depth -= 1
            } else {
                depth += 1
            }
        }
        return true
    }

    private static func sha256(
        ofFileAt path: String,
        expected: EntryMetadata,
        expectedSize: Int64,
        trustedOwner: uid_t,
        buffer: inout [UInt8]
    ) -> [UInt8]? {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var st = stat()
        guard fstat(fd, &st) == 0,
              st.st_mode & S_IFMT == S_IFREG,
              st.st_uid == trustedOwner,
              st.st_mode & (S_IWGRP | S_IWOTH) == 0,
              st.st_dev == expected.dev,
              st.st_ino == expected.ino,
              st.st_mode == expected.mode,
              Int64(st.st_size) == expectedSize,
              st.st_mtimespec.tv_sec == expected.mtimeSec,
              st.st_mtimespec.tv_nsec == expected.mtimeNsec
        else { return nil }

        var ctx = CC_SHA256_CTX()
        CC_SHA256_Init(&ctx)
        var totalRead: Int64 = 0
        while true {
            let count = buffer.withUnsafeMutableBytes { buf in
                read(fd, buf.baseAddress, buf.count)
            }
            if count > 0 {
                totalRead += Int64(count)
                if totalRead > expectedSize {
                    return nil
                }
                buffer.withUnsafeBytes { buf in
                    _ = CC_SHA256_Update(&ctx, buf.baseAddress, CC_LONG(count))
                }
            } else if count == 0 {
                break
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }
        guard totalRead == expectedSize else { return nil }

        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        CC_SHA256_Final(&digest, &ctx)
        return digest
    }
}
