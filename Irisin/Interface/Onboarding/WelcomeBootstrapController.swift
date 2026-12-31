//
//  WelcomeBootstrapController.swift
//  Irisin
//

import SnapKit
import Then
import UIKit

/// The page after onboarding's last while the jailbreak's manifest is not
/// carried out, and the only one for a user past onboarding: the packages the
/// device does not have. Nothing starts by itself: Install asks the owner and
/// hands the manifest to `BootstrapInstallController`. After Not Now, which the
/// manifest may leave out, the page comes back at the next launch.
final class WelcomeBootstrapController: UIViewController, UITableViewDelegate {
    private let manifest: BootstrapManifest
    private let onInstall: (UIViewController) -> Void
    /// Install was tapped and the owner is being asked.
    private var asking: Task<Void, Never>?
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    private lazy var dataSource = UITableViewDiffableDataSource<Int, BootstrapManifest.Package>(
        tableView: tableView
    ) { table, indexPath, package in
        let cell = table.dequeueReusableCell(withIdentifier: "package", for: indexPath)
        var content = UIListContentConfiguration.cell()
        content.image = .packageDefaultIcon
        content.imageProperties.maximumSize = CGSize(width: 32, height: 32)
        content.imageProperties.cornerRadius = 7
        content.text = package.identity
        content.secondaryText = package.version
        cell.contentConfiguration = content
        return cell
    }

    init(manifest: BootstrapManifest, onInstall: @escaping (UIViewController) -> Void) {
        self.manifest = manifest
        self.onInstall = onInstall
        super.init(nibName: nil, bundle: nil)
        navigationItem.largeTitleDisplayMode = .always
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        BootstrapSetup.wasShown = true
        title = String(localized: "Install Base System")
        view.backgroundColor = .groupedBackground

        let actionBar = WelcomeActionBar(
            title: String(localized: "Install"),
            secondaryTitle: manifest.allowsNotNow ? String(localized: "Not Now") : nil,
            action: { [weak self] in self?.install() },
            secondaryAction: { [weak self] in self?.dismiss(animated: true) }
        )
        view.addSubview(tableView)
        view.addSubview(actionBar)
        tableView.snp.makeConstraints { x in
            x.top.leading.trailing.equalToSuperview()
            x.bottom.equalTo(actionBar.snp.top)
        }
        actionBar.snp.makeConstraints { x in
            x.leading.trailing.bottom.equalToSuperview()
        }

        tableView.backgroundColor = .groupedBackground
        tableView.allowsSelection = false
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "package")
        tableView.dataSource = dataSource
        tableView.delegate = self

        var snapshot = NSDiffableDataSourceSnapshot<Int, BootstrapManifest.Package>()
        snapshot.appendSections([0])
        snapshot.appendItems(BootstrapSetup.missingPackages(of: manifest))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    /// The owner says yes here, while they hold the device: what follows runs
    /// to its end on its own.
    private func install() {
        guard asking == nil else { return }
        asking = Task { [weak self] in
            let confirmed = await OperationConfirmation.confirm()
            guard let self else { return }
            asking = nil
            if confirmed {
                onInstall(self)
            }
        }
    }

    /// The note in the style of the Add Repositories page's.
    func tableView(_: UITableView, viewForHeaderInSection _: Int) -> UIView? {
        var configuration = UIListContentConfiguration.groupedHeader()
        configuration.text = String(localized: "Your custom firmware needs these packages. Irisin adds their repositories and installs them.")
        return UITableViewHeaderFooterView().then { $0.contentConfiguration = configuration }
    }
}
