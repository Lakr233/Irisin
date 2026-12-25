//
//  JailbreakRoot.swift
//  Irisin
//
//  Created by Lakr Aream on 2026/9/7.
//  Copyright © 2026 Lakr Aream. All rights reserved.
//

import Foundation
import IrisinClient
import IrisinProtocol

/// Single source of truth for where the jailbreak bootstrap lives.
/// rootless (Dopamine): `/var/jb` via libroot.dylib, else that path as fallback.
/// roothide: randomized path, read from libroothide through the `.jbroot` symlink roothide keeps beside the app.
/// simulator: the directory `SimulatorDaemon` installs into, spelled rootless.
/// embedded: the directory the app around it named, spelled from `/`.
nonisolated enum JailbreakRoot {
    #if targetEnvironment(simulator)
        static let prefix = HostEnvironment.installRoot ?? DaemonLink.simulatedInstallRoot
        static let isRoothide = false
    #else
        static let prefix = HostEnvironment.installRoot ?? libraryRoot.prefix
        static let isRoothide = HostEnvironment.installRoot == nil && libraryRoot.isRoothide
    #endif

    /// libroot defines the rootfs prefix as empty on Dopamine and `/rootfs`
    /// on roothide. Older implementations may omit that API: only then
    /// compare `/var/jb` with its target, never just their spelling.
    /// See https://github.com/opa334/libroot#providing-paths.
    static func isRoothide(prefix: String, rootlessPrefix: String, rootfsPrefix: String? = nil) -> Bool {
        if let rootfsPrefix {
            return rootfsPrefix == "/rootfs"
        }
        guard prefix != rootlessPrefix else { return false }
        guard let root = ProcessPath.canonical(prefix),
              let rootless = ProcessPath.canonical(rootlessPrefix)
        else { return true }
        return root != rootless
    }

    /// The roothide bootstrap an app bundle is installed in, from the
    /// bundle's own path, which is how libroothide finds its root too
    /// (`init.c` reads it off its own image path). The `.jbroot` link
    /// beside the app is made by roothide's dpkg hook or by the jailbreak
    /// when it loads a binary, so an install that went through neither has
    /// no link and the path is the only evidence there is. The path is read
    /// as spelled: resolving it could only lose the name being looked for.
    static func roothideRoot(ofBundleAt bundlePath: String) -> String? {
        RoothideRoot.root(ofPath: bundlePath)
    }

    private static let libraryRoot: (prefix: String, isRoothide: Bool) = {
        if let root = roothideRoot(ofBundleAt: Bundle.main.bundlePath) {
            return (root, true)
        }
        // roothide does not ship libroot.dylib, probe its own library first
        let roothideLibrary = Bundle.main.bundlePath + "/.jbroot/usr/lib/libroothide.dylib"
        if let handle = dlopen(roothideLibrary, RTLD_NOW),
           let symbol = dlsym(handle, "jbroot")
        {
            typealias JBRoot = @convention(c) (UnsafePointer<CChar>) -> UnsafePointer<CChar>?
            if let value = unsafeBitCast(symbol, to: JBRoot.self)("/") {
                let root = String(cString: value)
                return (root.hasSuffix("/") ? String(root.dropLast()) : root, true)
            }
        }
        if let handle = dlopen("@rpath/libroot.dylib", RTLD_NOW),
           let symbol = dlsym(handle, "libroot_get_jbroot_prefix")
        {
            typealias Prefix = @convention(c) () -> UnsafePointer<CChar>?
            if let value = unsafeBitCast(symbol, to: Prefix.self)() {
                let root = String(cString: value)
                let rootfs = dlsym(handle, "libroot_get_root_prefix")
                    .flatMap { unsafeBitCast($0, to: Prefix.self)() }
                    .map { String(cString: $0) }
                return (root, isRoothide(prefix: root, rootlessPrefix: "/var/jb", rootfsPrefix: rootfs))
            }
        }
        return ("/var/jb", false)
    }()

    /// A bootstrap path spelled with the daemon's install root when the
    /// daemon has answered, and with libroot's prefix until then. The two
    /// can disagree on a bootstrap libroot was not built for.
    static func installedPath(_ absolutePath: String) -> String {
        if let backend = PrivilegedBackend.backend, backend.canInstall {
            return backend.installRoot + absolutePath
        }
        return path(absolutePath)
    }

    /// A path as a package and dpkg's lists spell it, where a syscall finds
    /// it: under the prefix the path already carries on rootless, under the
    /// jbroot on roothide, whose lists are written from inside the vroot, and
    /// under the install root of a copy inside another app.
    static func diskPath(ofListed path: String) -> String {
        guard !isRoothide, HostEnvironment.installRoot == nil else { return installedPath(path) }
        let rootless = "/var/jb"
        guard path == rootless || path.hasPrefix(rootless + "/") else { return path }
        return installedPath(String(path.dropFirst(rootless.count)))
    }

    /// map a bootstrap-relative absolute path, eg `/Library/dpkg/status`, onto this device
    static func path(_ absolutePath: String) -> String {
        prefix + absolutePath
    }
}
