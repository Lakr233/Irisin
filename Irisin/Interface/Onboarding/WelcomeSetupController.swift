//
//  WelcomeSetupController.swift
//  Irisin
//

import AptRepository
import AptResolver
import Dog
import SnapKit
import Then
import UIKit

/// Initial Setup, the page after onboarding's last while the jailbreak's
/// manifest is not carried out, and the only one for a user past onboarding.
/// It works by itself from the moment it is on screen: the repositories are
/// added and refreshed, the missing packages queued and downloaded, the owner
/// asked, and the operation page takes its place in the sheet. The rows are
/// the queue's and the Repositories page's own, each filling as its download
/// moves. It waits for the user only when `BootstrapSetup.needsReview` says
/// so, when the owner did not confirm, and after a failure, whose reason heads
/// the list. Not Now leaves what is queued in the queue.
final class WelcomeSetupController: UIViewController, UITableViewDelegate {
    nonisolated enum Section: Hashable {
        /// No rows: where the list comes from, over everything.
        case note
        case failure
        case repositories
        case changes(QueueChange.Kind, dependencies: Bool)
    }

    nonisolated enum Row: Hashable {
        case failure(String)
        case repository(URL)
        /// Asked for by the manifest, before there is a plan that has it.
        case package(String)
        case change(QueueChange)
    }

    private enum Stage {
        case refreshing, resolving, downloading, preparing
        /// Confirm goes on with the plan on screen.
        case review
        case failed(String)
        /// Nothing was left to install.
        case finished
    }

    private let manifest: BootstrapManifest
    private var work: Task<Void, Never>?
    /// The queue has the manifest's packages, so the rows are its plan.
    private var isQueued = false
    private var scriptsAccepted = false
    private var stage = Stage.refreshing {
        didSet { stageChanged() }
    }

    private lazy var icons = PackageIconCache { [weak self] in self?.applySnapshot() }
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private lazy var actionBar = WelcomeActionBar(
        title: String(localized: "Refreshing…"),
        secondaryTitle: String(localized: "Not Now"),
        action: { [weak self] in self?.primaryAction() },
        secondaryAction: { [weak self] in
            self?.work?.cancel()
            self?.dismiss(animated: true)
        }
    )

    private lazy var dataSource: EditableTableDiffableDataSource<Section, Row> = .init(
        tableView: tableView
    ) { [unowned self] (table: UITableView, indexPath: IndexPath, row: Row) -> UITableViewCell in
        switch row {
        case let .repository(url):
            let cell = table.dequeueReusableCell(withIdentifier: "repository", for: indexPath) as! RepositoryTableCell
            cell.backgroundColor = .cardBackground
            cell.selectionStyle = .none
            cell.contentInsets = UIEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
            cell.coordinatedCell.opensRepository = false
            cell.setRepository(withUrl: url)
            return cell
        case let .change(change):
            let cell = table.dequeueReusableCell(withIdentifier: "change", for: indexPath) as! QueuePackageCell
            let queue = PackageQueue.shared
            cell.apply(
                change.content(
                    icon: icons.icon(of: change.package),
                    details: [change.versions] + change.details(in: queue.plan, cleanup: queue.cleanup)
                ),
                download: change.kind != .remove && change.package.localFileURL == nil ? change.package : nil,
                opens: false
            )
            return cell
        case let .package(identity):
            let cell = table.dequeueReusableCell(withIdentifier: "package", for: indexPath)
            // the two lines and the icon the change that replaces it has
            var content = UIListContentConfiguration.subtitleCell()
            content.image = .packageDefaultIcon
            content.imageProperties.maximumSize = CGSize(width: 32, height: 32)
            content.imageProperties.reservedLayoutSize = CGSize(width: 32, height: 32)
            content.imageProperties.cornerRadius = 7
            content.text = identity
            content.textProperties.font = .bodyEmphasized
            content.textProperties.color = .textTitle
            content.textProperties.numberOfLines = 1
            content.secondaryText = String(localized: "Waiting")
            content.secondaryTextProperties.font = .footnote
            content.secondaryTextProperties.color = .textSubtitle
            cell.contentConfiguration = content
            cell.selectionStyle = .none
            return cell
        case let .failure(reason):
            let cell = table.dequeueReusableCell(withIdentifier: "package", for: indexPath)
            var content = cell.defaultContentConfiguration()
            content.text = reason
            content.textProperties.font = .footnote
            content.textProperties.color = .operationFailed
            content.image = UIImage(systemName: "exclamationmark.triangle")
            content.imageProperties.tintColor = .operationFailed
            cell.contentConfiguration = content
            cell.selectionStyle = .none
            return cell
        }
    }

    init(manifest: BootstrapManifest) {
        self.manifest = manifest
        super.init(nibName: nil, bundle: nil)
        navigationItem.largeTitleDisplayMode = .always
        // Not Now is the way out; the pages before it are answered
        navigationItem.hidesBackButton = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        BootstrapSetup.wasShown = true
        title = String(localized: "Initial Setup")
        view.backgroundColor = .groupedBackground

        tableView.backgroundColor = .groupedBackground
        tableView.register(RepositoryTableCell.self, forCellReuseIdentifier: "repository")
        tableView.register(QueuePackageCell.self, forCellReuseIdentifier: "change")
        tableView.register(ListContentCell.self, forCellReuseIdentifier: "package")
        tableView.dataSource = dataSource
        tableView.delegate = self
        dataSource.defaultRowAnimation = .fade
        dataSource.headerTitle = { section in
            switch section {
            case .note, .failure: nil
            case .repositories: String(localized: "Repositories")
            case let .changes(kind, dependencies): kind.title(dependencies: dependencies)
            }
        }
        view.addSubview(tableView)
        view.addSubview(actionBar)
        tableView.snp.makeConstraints { x in
            x.top.leading.trailing.equalToSuperview()
            x.bottom.equalTo(actionBar.snp.top)
        }
        actionBar.snp.makeConstraints { x in
            x.leading.trailing.bottom.equalToSuperview()
        }

        // before the first rows, which draw what the center holds
        BootstrapSetup.addRepositories(of: manifest)
        stageChanged()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // what follows may ask the owner or replace this page, and neither
        // can happen while the page is still coming in
        if work == nil {
            run { await $0.setUp() }
        }
    }

    // MARK: - Work

    private func run(_ body: @escaping (WelcomeSetupController) async -> Void) {
        work?.cancel()
        work = Task { [weak self] in
            guard let self else { return }
            await body(self)
        }
    }

    private func primaryAction() {
        switch stage {
        case .refreshing, .resolving, .downloading, .preparing:
            break
        case .review:
            run { await $0.install(reviewed: true) }
        case .failed:
            scriptsAccepted = false
            BootstrapSetup.addRepositories(of: manifest)
            stage = .refreshing
            run { await $0.setUp() }
        case .finished:
            dismiss(animated: true)
        }
    }

    private func setUp() async {
        await BootstrapSetup.repositoriesRefreshed(of: manifest)
        guard !Task.isCancelled else { return }
        // done already when only repositories were missing
        BootstrapSetup.settle()
        guard !BootstrapSetup.missingPackages(of: manifest).isEmpty else {
            stage = .finished
            return
        }
        stage = .resolving
        let failure = await BootstrapSetup.queueMissingPackages(of: manifest)
        guard !Task.isCancelled else { return }
        if let failure {
            return fail(failure)
        }
        isQueued = true
        await install(reviewed: false)
    }

    /// Downloads what the queue installs, then runs it: by itself, or once
    /// the user has `reviewed` a plan that asks for that.
    private func install(reviewed: Bool) async {
        guard let plan = await downloadedPlan() else { return }
        guard reviewed || !BootstrapSetup.needsReview(plan, of: manifest) else {
            stage = .review
            return
        }
        // every file is placed before any script runs, as the queue page
        // offers first where there is no dpkg
        let bootstrapInstall = !QueueInstallChecks.hasDpkg(plan) && plan.allowsBootstrapInstall
        if !QueueInstallChecks.hasDpkg(plan), !bootstrapInstall, !scriptsAccepted {
            let names = await QueueInstallChecks.packagesRunningScripts(in: plan)
            guard !Task.isCancelled else { return }
            if !names.isEmpty {
                stage = .review
                return warnAboutScripts(names) { [weak self] in
                    self?.scriptsAccepted = true
                    self?.run { await $0.install(reviewed: true) }
                }
            }
        }
        stage = .preparing
        let confirmed = await OperationConfirmation.confirm()
        guard !Task.isCancelled else { return }
        guard confirmed else {
            stage = .review
            return
        }
        let payload = await Installer.shared.createOperationPayload(plan: plan, bootstrapInstall: bootstrapInstall)
        // Not Now while the files were staged: nothing runs
        guard !Task.isCancelled, view.window != nil else { return }
        guard let payload, !payload.transaction.stages.isEmpty else {
            let report = PackageActionReport.shared.allAvailable()
            return fail(report.isEmpty ? String(localized: "Unable to prepare this operation. Try again.") : report)
        }
        // in place of this page: Try Again is the operation page's from here
        navigationController?.setViewControllers([OperationController(operation: payload)], animated: true)
    }

    /// The queue's plan once every file it installs is here; nil after a
    /// failure, or when the user left. A repository written meanwhile has the
    /// queue solved again, and the new plan's files are waited for as well.
    private func downloadedPlan() async -> ResolutionPlan? {
        while !Task.isCancelled {
            let queue = PackageQueue.shared
            guard queue.blocked == nil, let plan = queue.plan else {
                fail(queue.blocked ?? String(localized: "Unable to prepare this operation. Try again."))
                return nil
            }
            stage = .downloading
            let failure = await Downloads.shared.awaitFiles(
                of: plan.install.filter { $0.localFileURL == nil },
                in: plan.id
            ) { [weak self] in
                self?.refreshVisibleProgress()
            }
            guard !Task.isCancelled else { return nil }
            refreshVisibleProgress()
            if let failure {
                fail(failure)
                return nil
            }
            if queue.plan?.id == plan.id {
                return plan
            }
        }
        return nil
    }

    private func fail(_ reason: String) {
        Dog.shared.join("Bootstrap", "initial setup stopped: \(reason)", level: .error)
        stage = .failed(reason)
        UIAccessibility.post(notification: .announcement, argument: reason)
    }

    // MARK: - Content

    private func stageChanged() {
        let (title, isBusy) = switch stage {
        case .refreshing: (String(localized: "Refreshing…"), true)
        case .resolving, .preparing: (String(localized: "Preparing…"), true)
        case .downloading: (String(localized: "Downloading…"), true)
        case .review: (String(localized: "Confirm"), false)
        case .failed: (String(localized: "Try Again"), false)
        case .finished: (String(localized: "Done"), false)
        }
        let offersNotNow = if case .finished = stage {
            false
        } else {
            true
        }
        actionBar.show(title: title, isBusy: isBusy, offersSecondary: offersNotNow)
        applySnapshot()
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.note])
        if case let .failed(reason) = stage {
            snapshot.appendSections([.failure])
            snapshot.appendItems([.failure(reason)], toSection: .failure)
        }
        if !manifest.repositories.isEmpty {
            snapshot.appendSections([.repositories])
            snapshot.appendItems(manifest.repositories.map(\.url).uniqued().map(Row.repository), toSection: .repositories)
        }
        let queue = PackageQueue.shared
        if isQueued, let plan = queue.plan {
            let changes = QueueChange.changes(of: plan, requested: Set(queue.actions.map(\.identity)))
            for group in QueueChange.sections(of: changes.values) {
                let section = Section.changes(group.kind, dependencies: group.dependencies)
                snapshot.appendSections([section])
                snapshot.appendItems(group.changes.map(Row.change), toSection: section)
            }
        } else {
            let missing = BootstrapSetup.missingPackages(of: manifest)
            if !missing.isEmpty {
                let section = Section.changes(.install, dependencies: false)
                snapshot.appendSections([section])
                snapshot.appendItems(missing.map(Row.package), toSection: section)
            }
        }
        snapshot.reconfigureItems(survivingFrom: dataSource.snapshot())
        dataSource.apply(snapshot, animatingDifferences: view.shouldAnimateDiff)
    }

    private func refreshVisibleProgress() {
        for case let cell as QueuePackageCell in tableView.visibleCells {
            cell.refreshProgress(animated: true)
        }
    }

    // MARK: - Table View

    func tableView(_: UITableView, shouldHighlightRowAt _: IndexPath) -> Bool {
        false
    }

    /// The note in the style of the Add Repositories page's.
    func tableView(_: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard dataSource.sectionIdentifier(for: section) == .note else { return nil }
        var configuration = UIListContentConfiguration.groupedHeader()
        configuration.text = String(
            localized: "Your custom firmware asks for these repositories and packages. Irisin adds and installs them for you."
        )
        return UITableViewHeaderFooterView().then { $0.contentConfiguration = configuration }
    }
}
