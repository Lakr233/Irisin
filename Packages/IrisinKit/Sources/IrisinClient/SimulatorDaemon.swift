#if targetEnvironment(simulator)
    import Foundation
    import IrisinInstaller

    /// The simulator's install root: a directory in the app's container that
    /// stands in for a rootless `/var/jb`. What a Mac must not have done to
    /// it is left out by the installer: maintainer scripts, icli and signals
    /// are announced and not carried out.
    enum SimulatorDaemon {
        /// Deleting the directory is a fresh device: the installer creates the
        /// dpkg database it does not find, and the firmware record comes back.
        static let installer: InProcessInstaller = {
            let root = NSHomeDirectory() + "/Documents/SimulatorRoot"
            let os = ProcessInfo.processInfo.operatingSystemVersion
            try? FirmwareRecord.write(
                version: "\(os.majorVersion).\(os.minorVersion)",
                architecture: "iphoneos-arm64",
                under: root
            )
            return InProcessInstaller(
                installRoot: root,
                layout: BootstrapLayout(kind: .rootless(prefix: BootstrapLayout.rootlessPrefix), mount: root),
                system: .simulated
            )
        }()
    }
#endif
