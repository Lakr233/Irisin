import Dog
import UIKit

/// `Irisin/Application/HostActions.swift` for a copy inside another app: each
/// action is that app's hook, and one it did not set is not offered.
enum HostActions {
    private static var hooks: IrisinHooks? {
        IrisinSession.current?.hooks
    }

    static var rebuildsIcons: Bool {
        hooks?.rebuildIconCache != nil
    }

    static var reloadsHomeScreen: Bool {
        hooks?.reloadHomeScreen != nil
    }

    static var restartsProcesses: Bool {
        IrisinSession.current?.canRestartProcesses ?? false
    }

    static func rebuildIcons() async -> OperationMonitor.Outcome {
        await outcome("rebuildIconCache") { try await hooks?.rebuildIconCache?() }
    }

    static func restartProcesses() async -> OperationMonitor.Outcome {
        await outcome("restartProcesses") { try await IrisinSession.current?.restartProcesses() }
    }

    static func reloadHomeScreen() {
        reloadHomeScreen(from: nil)
    }

    static func reloadHomeScreen(from controller: UIViewController?) {
        Task {
            let outcome = await outcome("reloadHomeScreen") { try await hooks?.reloadHomeScreen?() }
            guard case let .failed(reason) = outcome else { return }
            (controller ?? IrisinSession.current?.topController)?
                .presentNotice(title: "Unable to Reload Home Screen", message: reason)
        }
    }

    /// Irisin is part of the app here, and no package replaces it.
    static func finishUpdate(from controller: UIViewController, registering _: Bool) {
        controller.dismiss(animated: true)
    }

    private static func outcome(
        _ name: String,
        of action: () async throws -> Void
    ) async -> OperationMonitor.Outcome {
        do {
            Dog.shared.join("IrisinKit", "calling \(name)", level: .info)
            try await action()
            return .succeeded
        } catch {
            Dog.shared.join("IrisinKit", "\(name) failed: \(error)", level: .error)
            return .failed(error.localizedDescription)
        }
    }
}
