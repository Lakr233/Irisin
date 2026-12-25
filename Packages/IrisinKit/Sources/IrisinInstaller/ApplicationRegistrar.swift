import Foundation
import IrisinProtocol

/// icli (`SystemAccess.live`), asked to do the LaunchServices
/// work `uicache` used to and the graceful respring `sbreload` used to.
///
/// One closed request per operation and a reply dictionary that is read
/// rather than shown: the transcript gets one line per call, and icli's
/// message when it refused. Nothing the app sent is ever a request on its
/// own authority; the bundle paths come from the package database and the
/// applications directory.
package struct ApplicationRegistrar {
    package enum Request: Equatable {
        /// Register, or re-register an updated app at the same path. icli
        /// checks LaunchServices lists it afterwards.
        case register(bundle: String)
        /// Drop the registration, whether or not the bundle is still on
        /// disk. Not being registered is success.
        case unregister(bundle: String)
        /// Register new or moved bundles in the directory, skip unchanged
        /// ones, drop registrations whose bundle is gone.
        case refresh(directory: String)
        /// FrontBoard's relaunch action, the graceful fade `sbreload` sends,
        /// verified by the home screen's pid changing (PineBoard's on tvOS).
        case respring
    }

    enum Outcome {
        /// The reply.
        case done([String: Any])
        /// icli refused: the message it gave.
        case failed(String)

        var succeeded: Bool {
            if case .done = self {
                return true
            }
            return false
        }

        /// What to tell the user, when it went wrong.
        var reason: String {
            switch self {
            case .done: ""
            case let .failed(message): message
            }
        }
    }

    /// What icli refused with, or whatever stands in for it: the harness, a
    /// platform icli is not built for.
    package struct Refusal: Error {
        package let message: String

        package init(message: String) {
            self.message = message
        }
    }

    /// `SystemAccess.registrar`, except in the harness.
    let perform: (Request) throws -> [String: Any]

    func register(bundleAt kernelPath: String) -> Outcome {
        run(.register(bundle: kernelPath))
    }

    func unregister(bundleAt kernelPath: String) -> Outcome {
        run(.unregister(bundle: kernelPath))
    }

    /// A reply that lists failures is a failure.
    func refresh(directory: String) -> Outcome {
        let outcome = run(.refresh(directory: directory))
        guard case let .done(reply) = outcome else { return outcome }
        let failed = (reply["failed"] as? [Any]) ?? []
        let unverified = (reply["unverified"] as? [Any]) ?? []
        guard failed.isEmpty, unverified.isEmpty else {
            return .failed("\(failed.count) failed, \(unverified.count) unverified")
        }
        return outcome
    }

    func respring() -> Outcome {
        run(.respring)
    }

    private func run(_ request: Request) -> Outcome {
        do {
            return try .done(perform(request))
        } catch {
            return .failed(Self.message(of: error))
        }
    }

    private static func message(of error: Error) -> String {
        if let refusal = error as? Refusal {
            return refusal.message
        }
        return String(describing: error)
    }
}
