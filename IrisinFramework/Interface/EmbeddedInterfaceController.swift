import UIKit

/// Irisin's interface as another app presents it.
final class EmbeddedInterfaceController: InterfaceHostController {
    private let activity = InterfaceActivity()
    /// Kept while the interface is on screen: a refresh that ends later is
    /// not announced over the other app's pages.
    private var repositoryIndicator: RepositoryUpdateIndicator?

    init() {
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        for (name, action) in [
            (UIApplication.didBecomeActiveNotification, #selector(applicationBecameActive)),
            (UIApplication.didEnterBackgroundNotification, #selector(applicationEnteredBackground)),
        ] {
            NotificationCenter.default.addObserver(self, selector: action, name: name, object: nil)
        }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // not when a page over it goes away
        guard repositoryIndicator == nil else { return }
        repositoryIndicator = RepositoryUpdateIndicator()
        repositoryIndicator?.start()
        AutomaticRefresh.start()
        activity.becameActive()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // the other app may as well dismiss the page we were presented from
        guard isBeingDismissed || presentingViewController == nil else { return }
        repositoryIndicator = nil
        AutomaticRefresh.stop()
        activity.enteredBackground()
    }

    @objc private func applicationBecameActive() {
        guard presentingViewController != nil else { return }
        activity.becameActive()
    }

    @objc private func applicationEnteredBackground() {
        activity.enteredBackground()
    }

    func open(package file: URL) {
        if presentedViewController != nil {
            dismiss(animated: true)
        }
        let page = DebOpenController()
        page.patternLocation = file
        page.openedInPlace = true
        pageStack?.pushViewController(page, animated: true)
    }
}

extension IrisinSession {
    /// The controller an alert can go over.
    var topController: UIViewController? {
        guard isPresented else { return nil }
        var top: UIViewController? = interfaceController
        while let next = top?.presentedViewController, !next.isBeingDismissed {
            top = next
        }
        return top
    }
}
