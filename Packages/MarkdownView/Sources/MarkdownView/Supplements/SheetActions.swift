@MainActor
enum FileExporter {
    static func export(_ data: Data, fileName: String, from view: UIView) {
        guard let presenter = view.topPresentingViewController else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("MarkdownViewExport", isDirectory: true)
        do {
            try? FileManager.default.removeItem(at: dir)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = dir.appendingPathComponent(fileName)
            try data.write(to: url)
            presenter.present(UIDocumentPickerViewController(forExporting: [url], asCopy: true), animated: true)
        } catch {
            assertionFailure("Could not stage \(fileName) for export: \(error)")
        }
    }

    static func copy(_ text: String, notify: Bool = false) {
        UIPasteboard.general.string = text
        if notify {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }
}

struct SheetMenuActions {
    let copy: () -> Void
    let download: () -> Void
    let close: () -> Void

    @MainActor
    static func export(copyText: String, data: Data, fileName: String, from view: @escaping () -> UIView?, close: @escaping () -> Void) -> SheetMenuActions {
        SheetMenuActions(
            copy: { FileExporter.copy(copyText, notify: true) },
            download: {
                if let view = view() {
                    FileExporter.export(data, fileName: fileName, from: view)
                }
            },
            close: close
        )
    }

    fileprivate static var moreTitle: String {
        String(localized: "More", bundle: MarkdownViewStrings.bundle, comment: "Button that opens a sheet's menu of actions.")
    }

    fileprivate static var closeTitle: String {
        String(localized: "Close", bundle: MarkdownViewStrings.bundle, comment: "Menu item that closes a code or table sheet.")
    }

    fileprivate var menuSpecs: [(title: String, symbol: String, action: () -> Void)] {
        [(TableTitleText.copy, TableSymbol.copy, copy), (TableTitleText.download, TableSymbol.download, download), (Self.closeTitle, "chevron.down", close)]
    }
}

extension UIView {
    var topPresentingViewController: UIViewController? {
        guard var presenter = sequence(first: self as UIResponder, next: \.next).first(where: { $0 is UIViewController }) as? UIViewController else { return nil }
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        return presenter
    }
}

extension UIBarButtonItem {
    @MainActor
    static func sheetMenu(_ actions: SheetMenuActions) -> UIBarButtonItem {
        let menu = UIMenu(children: actions.menuSpecs.map { spec in
            UIAction(title: spec.title, image: UIImage(systemName: spec.symbol)) { _ in spec.action() }
        })
        let item = UIBarButtonItem(image: UIImage(systemName: "ellipsis"), menu: menu)
        item.accessibilityLabel = SheetMenuActions.moreTitle
        return item
    }
}
