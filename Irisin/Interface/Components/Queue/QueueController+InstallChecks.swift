//
//  QueueController+InstallChecks.swift
//  Irisin
//

import AlertController
import UIKit

extension QueueController {
    /// Bootstrap Install (when the plan allows it), Install Anyway or
    /// Cancel. Returns once the alert is gone, so what comes next can be
    /// presented.
    func askWithoutDpkg(offersBootstrap: Bool) async -> QueueInstallChecks.DpkgAnswer {
        // a second tap while the first alert is up, or a page on its way
        // out: nothing would come up, and nothing would ever answer
        guard presentedViewController == nil, view.window != nil else { return .cancel }
        var message = String(localized: "dpkg is not installed on this system, so the tools the packages' scripts need may be missing.")
        if offersBootstrap {
            message += "\n\n" + String(localized: "Bootstrap Install places every package's files before any script runs.")
        }
        return await withCheckedContinuation { continuation in
            let alert = AlertViewController(
                title: .resolved("dpkg Is Not Installed"),
                message: .resolved(.init(message))
            ) { context in
                if offersBootstrap {
                    context.addAction(title: .resolved("Bootstrap Install"), attribute: .accent) {
                        context.dispose { continuation.resume(returning: .bootstrapInstall) }
                    }
                }
                context.addAction(title: .resolved("Install Anyway")) {
                    context.dispose { continuation.resume(returning: .installAnyway) }
                }
                context.addAction(title: .resolved("Cancel")) {
                    context.dispose { continuation.resume(returning: .cancel) }
                }
            }
            present(alert, animated: true)
        }
    }

    /// The packages that run scripts, before a queue with no dpkg under it
    /// goes on. `onConfirm` runs on Install Anyway.
    func warnAboutScripts(_ names: [String], onConfirm: @escaping () -> Void) {
        let list = String(list: names)
        guard !HostEnvironment.isEmbedded else {
            presentConfirmation(
                title: "Scripts Will Be Skipped",
                message: String.LocalizationValue(
                    String(localized: "These packages run scripts, which Irisin skips here: \(list). Some features may not work.")
                ),
                confirmTitle: "Confirm",
                onConfirm: onConfirm
            )
            return
        }
        presentConfirmation(
            title: "Installation Likely to Fail",
            message: String.LocalizationValue(
                String(localized: "These packages run scripts that this system may not be able to run: \(list). The installation is likely to fail.")
            ),
            confirmTitle: "Install Anyway",
            destructive: true,
            onConfirm: onConfirm
        )
    }
}
