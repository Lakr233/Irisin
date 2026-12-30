import AptRepository
import Foundation
@testable import irisin
import Testing

struct DownloadArrivalTests {
    private func status(file: String? = nil, error: String? = nil) throws -> Downloads.Status {
        try Downloads.Status(
            package: Package(identity: "wiki.qaq.test", payload: [:], repoRef: nil),
            url: #require(URL(string: "https://a.example/test.deb")),
            file: file.map { URL(fileURLWithPath: $0) },
            errorDescription: error
        )
    }

    @Test func aFinishedDownloadIsWhatItsStatusSays() throws {
        #expect(try Downloads.arrival(status: status(file: "/test.deb"), isDownloading: false) == .here)
        #expect(try Downloads.arrival(status: status(error: "No"), isDownloading: false) == .failed("No"))
    }

    /// A repository moved a new build under the same address: the file of the
    /// last download is on its way out, and staging with it failed.
    @Test func whatTheLastDownloadLeftIsNotThisOnes() throws {
        #expect(try Downloads.arrival(status: status(file: "/test.deb"), isDownloading: true) == .running)
        #expect(try Downloads.arrival(status: status(error: "No"), isDownloading: true) == .running)
        #expect(Downloads.arrival(status: nil, isDownloading: true) == .running)
    }

    @Test func aDownloadNobodyRunsWasStopped() throws {
        #expect(Downloads.arrival(status: nil, isDownloading: false) == .stopped)
        #expect(try Downloads.arrival(status: status(), isDownloading: false) == .stopped)
    }
}
