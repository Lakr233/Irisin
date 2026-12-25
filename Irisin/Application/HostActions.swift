//
//  HostActions.swift
//  Irisin
//

import IrisinProtocol
import UIKit

/// What Irisin does to the system around it once packages changed. The app
/// asks irisind.
///
/// `IrisinKit` compiles `IrisinFramework/Host/HostActions.swift` in place of
/// this file, with the same names, and hands each action to the app around
/// it. A screen offers only what is answered for here.
enum HostActions {
    static let rebuildsIcons = true
    static let reloadsHomeScreen = true
    static let restartsProcesses = false

    static func rebuildIcons() async -> OperationMonitor.Outcome {
        await PrivilegedBackend.runMaintenance(.rebuildIconCache)
    }

    /// After an operation, whose page has closed: the home screen restarts
    /// and this app with it.
    static func reloadHomeScreen() {
        UIApplication.prepareForExitAndSuspend()
        Task { await PrivilegedBackend.run(.respring) }
    }

    /// From Settings. Suspends the app and asks the daemon a moment later, so
    /// the suspend lands first. Without a daemon there is nothing to ask, and
    /// the app says so instead of leaving.
    static func reloadHomeScreen(from controller: UIViewController?) {
        guard case .daemon = PrivilegedBackend.backend else {
            controller?.presentNotice(
                title: "Browsing Only",
                message: "Install the Irisin package to use this action."
            )
            return
        }
        UIApplication.prepareForExitAndSuspend()
        Task {
            try? await Task.sleep(seconds: 1)
            await PrivilegedBackend.run(.respring)
        }
    }

    static func restartProcesses() async -> OperationMonitor.Outcome {
        .succeeded
    }

    /// The transaction replaced this app.
    static func finishUpdate(from controller: UIViewController, registering: Bool) {
        OwnRegistration.finishUpdate(from: controller, registering: registering)
    }
}
