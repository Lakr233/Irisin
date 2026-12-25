public import Foundation

/// Where Irisin keeps things inside your app.
///
/// The three directories are yours to choose: anywhere your app can write,
/// none of them inside another. They are created when missing. Irisin owns
/// everything in them; keep nothing else there.
public nonisolated struct IrisinConfiguration: Sendable {
    /// The architecture of the packages Irisin installs inside another app.
    public static let liteArchitecture = "iphoneos-arm64e-lite"

    /// Repositories, the package catalogue, settings and logs.
    public var documentsDirectory: URL
    /// Downloaded `.deb` files and downloads under way. Losing them costs a
    /// download, so a caches directory will do.
    public var archivesDirectory: URL
    /// Installed packages. Their `/` is this directory.
    public var libraryDirectory: URL
    /// What a package's `Architecture` has to say to be installed. Packages
    /// for `all` are installed too.
    public var architecture = liteArchitecture
    /// The repositories added the first time Irisin starts, one source line
    /// each: an address, or `deb <url> <suite> <components>`. nil adds
    /// Irisin's own choice.
    public var repositories: [String]?

    public init(documentsDirectory: URL, archivesDirectory: URL, libraryDirectory: URL) {
        self.documentsDirectory = documentsDirectory
        self.archivesDirectory = archivesDirectory
        self.libraryDirectory = libraryDirectory
    }
}

/// Why Irisin could not start.
public nonisolated enum IrisinError: Error, Equatable {
    /// One process runs one Irisin. The session there is is
    /// `IrisinSession.current`.
    case alreadyStarted
    /// Not a file URL, or not writable.
    case directoryNotWritable(URL)
    /// The second directory is the first, or is inside it.
    case directoriesOverlap(URL, URL)
    /// Not a name a Debian architecture can have.
    case invalidArchitecture(String)
}

extension IrisinError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .alreadyStarted: "Irisin has already started in this process."
        case let .directoryNotWritable(url): "Irisin cannot write to \(url.path)."
        case let .directoriesOverlap(outer, inner): "\(inner.path) is inside \(outer.path)."
        case let .invalidArchitecture(name): "\(name) is not an architecture name."
        }
    }
}
