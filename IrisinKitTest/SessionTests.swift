import Foundation
import IrisinKit
import Testing

/// The framework as an app sees it: only what is public. The example app
/// around these tests holds the one session of the process.
@MainActor
struct SessionTests {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func configuration() -> IrisinConfiguration {
        IrisinConfiguration(
            documentsDirectory: root.appendingPathComponent("Documents"),
            archivesDirectory: root.appendingPathComponent("Archives"),
            libraryDirectory: root.appendingPathComponent("Library")
        )
    }

    private func session() async throws -> IrisinSession {
        for _ in 0 ..< 300 {
            if let session = IrisinSession.current {
                return session
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        return try #require(IrisinSession.current)
    }

    @Test func theExampleStartsWithAManifestOnDisk() async throws {
        let session = try await session()
        #expect(session.injection.generation >= 1)
        #expect(FileManager.default.fileExists(atPath: session.injection.manifest.path))
        #expect(FileManager.default.fileExists(atPath: session.injection.directory.path))
        #expect(!session.isPresented)
        #expect(!session.isChangingPackages)
    }

    @Test func oneProcessHasOneSession() async throws {
        _ = try await session()
        await #expect(throws: IrisinError.alreadyStarted) {
            try await IrisinSession.start(configuration())
        }
    }
}
