public extension BootstrapLayout {
    enum Kind: Equatable, Sendable {
        /// Rootful, or the Mac harness. Every mapping is the identity.
        case none
        /// A fixed prefix whose binaries speak real paths.
        case rootless(prefix: String)
        /// A randomly named jbroot whose binaries are vroot-linked, with the
        /// untouched iOS filesystem bridged back in at `/rootfs`.
        case roothide(jbroot: String)
        /// A directory in another app's sandbox. Packages spell their paths
        /// from `/`, and the directory is that `/`. iOS moves an app's
        /// container when it updates the app, so nothing kept inside may
        /// name the directory itself: links are written relative, and the
        /// recovery journal spells paths as packages do.
        case contained(root: String)
    }
}
