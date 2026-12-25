import AlertController
import MarkdownView
import PackageDepiction
import UIKit

/// `Irisin/Application/HostInterface.swift` for a copy inside another app,
/// whose own views keep their appearance: ours is set by the class at the top
/// of whatever Irisin presents.
enum HostInterface {
    private static let containers: [any UIAppearanceContainer.Type] = [
        InterfaceHostController.self,
        SheetNavigationController.self,
        AlertBaseController.self,
    ]

    /// Once, before the first view.
    static func prepare() {
        MarkdownViewStrings.bundle = HostEnvironment.strings
        PackageDepictionStrings.bundle = HostEnvironment.strings
        containers.forEach { adoptInterfaceAppearance(within: $0) }
        adoptAlertAppearance()
    }

    static func adopt(_ container: UIViewController) {
        // not the tint of the window we are in
        container.view.tintColor = .buttonNormal
    }

    static func adopt(prominent item: UIBarButtonItem) {
        // iOS 26 fills it with the window's tint, whatever the bar's is
        item.tintColor = .buttonNormal
    }

    static func addExit(to page: UIViewController?) {
        page?.navigationItem.leftBarButtonItem = UIBarButtonItem(
            systemItem: .close,
            primaryAction: UIAction { _ in IrisinSession.current?.dismiss() }
        )
    }
}
