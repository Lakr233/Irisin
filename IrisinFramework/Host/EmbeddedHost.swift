import Foundation
import IrisinProtocol

/// The configuration, checked: what `HostEnvironment` answers with. Set once,
/// before anything of Irisin's is touched.
nonisolated struct EmbeddedHost: Sendable {
    let documentsDirectory: URL
    let archivesDirectory: URL
    /// The library directory as the kernel spells it.
    let installRoot: String
    let architecture: String

    private static let adopted = LockedState<EmbeddedHost?>(initialState: nil)

    static func adopt(_ host: EmbeddedHost) {
        adopted.withLock { $0 = host }
    }

    static var current: EmbeddedHost {
        guard let host = adopted.withLock({ $0 }) else {
            preconditionFailure("Irisin was used before IrisinSession.start")
        }
        return host
    }

    init(_ configuration: IrisinConfiguration) throws {
        let architecture = configuration.architecture
        guard architecture.range(of: "^[a-z0-9][a-z0-9-]*$", options: .regularExpression) != nil,
              architecture != "all", architecture != "any"
        else { throw IrisinError.invalidArchitecture(architecture) }

        let urls = [
            configuration.documentsDirectory,
            configuration.archivesDirectory,
            configuration.libraryDirectory,
        ]
        let paths = try urls.map(Self.writableDirectory)
        for (outer, path) in paths.enumerated() {
            for (inner, other) in paths.enumerated() where inner != outer && (other + "/").hasPrefix(path + "/") {
                throw IrisinError.directoriesOverlap(urls[outer], urls[inner])
            }
        }
        documentsDirectory = URL(fileURLWithPath: paths[0], isDirectory: true)
        archivesDirectory = URL(fileURLWithPath: paths[1], isDirectory: true)
        installRoot = paths[2]
        self.architecture = architecture
    }

    private static func writableDirectory(_ url: URL) throws -> String {
        let files = FileManager.default
        guard url.isFileURL,
              (try? files.createDirectory(at: url, withIntermediateDirectories: true)) != nil,
              let path = ProcessPath.canonical(url.path),
              path != "/", files.isWritableFile(atPath: path)
        else { throw IrisinError.directoryNotWritable(url) }
        return path
    }
}
