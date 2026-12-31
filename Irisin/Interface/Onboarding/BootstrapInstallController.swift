//
//  BootstrapInstallController.swift
//  Irisin
//

import AptRepository
import AptResolver
import Combine
import Dog
import IrisinProtocol
import SnapKit
import Then
import UIKit

/// Carries the jailbreak's manifest out, from Install on onboarding's page for
/// it (`WelcomeBootstrapController`), which has the owner's word already: the
/// repositories are added and refreshed, the missing packages downloaded and
/// installed. The page is what has come down and how fast, then a ring a step.
/// Nothing closes it while it works. A failure ends the list with its reason
/// and offers Try Again, which goes through every step again, and Close. What
/// was installed may have brought root and mobile their default password: that
/// is warned about once it is installed, and again before the page closes. A
/// plan the user has to look at first is the Queue page's (`BootstrapSetup
/// .needsReview`), with the packages in it.
final class BootstrapInstallController: UIViewController {
    nonisolated enum Section: Hashable {
        case transfer, steps, failure
    }

    nonisolated enum Row: Hashable {
        case downloaded, speed
        case step(Step)
        case failure(String)
    }

    nonisolated enum Step: Int, CaseIterable {
        case repositories, download, install
    }

    private enum State: Equatable {
        case running, succeeded
        case failed(String)
    }

    private static let bytes = ByteCountFormatter().then {
        $0.countStyle = .file
        // "0 KB" before the first byte, not "Zero KB"
        $0.allowsNonnumericFormatting = false
    }

    private let manifest: BootstrapManifest
    private var state = State.running
    private var step = Step.repositories
    /// How far the running step is, when it counts.
    private var fraction: Double?
    private var transfer: (completed: Int64, total: Int64, speed: Int64)?
    private var work: Task<Void, Never>?
    /// The page was told to close and the passwords are being read.
    private var closing: Task<Void, Never>?
    /// The last run of the helper, for the log and for how the page closes.
    private var monitor: OperationMonitor?
    /// A run that Try Again followed changed the tweaks.
    private var changedTweaks = false
    private var progress: AnyCancellable?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let spinner = UIActivityIndicatorView(style: .medium).then {
        $0.color = .buttonNormal
        $0.isAccessibilityElement = true
        $0.accessibilityLabel = String(localized: "Operation in Progress")
        $0.startAnimating()
    }

    private lazy var menuItem = UIBarButtonItem(
        image: UIImage(systemName: "ellipsis"),
        menu: UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                completion([UIAction(
                    title: String(localized: "View Full Log"),
                    image: UIImage(systemName: "scroll"),
                    attributes: self?.monitor == nil ? .disabled : []
                ) { [weak self] _ in
                    guard let self, let monitor else { return }
                    navigationController?.pushViewController(OperationLogController(monitor: monitor), animated: true)
                }])
            },
        ])
    ).then { $0.accessibilityLabel = String(localized: "More") }

    private lazy var dataSource = UITableViewDiffableDataSource<Section, Row>(
        tableView: tableView
    ) { [unowned self] table, indexPath, row in
        switch row {
        case .downloaded:
            let amount = transfer.map { transfer in
                let done = Self.bytes.string(fromByteCount: transfer.completed)
                let total = Self.bytes.string(fromByteCount: transfer.total)
                return String(localized: "\(done) of \(total)")
            }
            return value(String(localized: "Downloaded"), amount, in: table, at: indexPath)
        case .speed:
            let speed = transfer.flatMap { transfer in
                step == .download && state == .running
                    ? String(localized: "\(Self.bytes.string(fromByteCount: transfer.speed))/s")
                    : nil
            }
            return value(String(localized: "Speed"), speed, in: table, at: indexPath)
        case let .step(step):
            let cell = table.dequeueReusableCell(withIdentifier: "step", for: indexPath) as! BootstrapStepCell
            cell.show(title(of: step), progress: progress(of: step))
            return cell
        case let .failure(reason):
            let cell = table.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            var content = UIListContentConfiguration.cell()
            content.text = reason
            content.textProperties.font = .footnote
            content.textProperties.color = .operationFailed
            content.image = UIImage(systemName: "exclamationmark.triangle")
            content.imageProperties.tintColor = .operationFailed
            cell.contentConfiguration = content
            return cell
        }
    }

    init(manifest: BootstrapManifest) {
        self.manifest = manifest
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    /// The page in the sheet it runs in.
    static func sheet(manifest: BootstrapManifest) -> UINavigationController {
        SheetNavigationController(rootViewController: BootstrapInstallController(manifest: manifest)).then {
            $0.navigationBar.prefersLargeTitles = true
            $0.modalPresentationStyle = .formSheet
            $0.isModalInPresentation = true
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Installing")
        navigationItem.largeTitleDisplayMode = .always

        tableView.backgroundColor = .groupedBackground
        tableView.allowsSelection = false
        tableView.register(BootstrapStepCell.self, forCellReuseIdentifier: "step")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "row")
        tableView.dataSource = dataSource
        dataSource.defaultRowAnimation = .fade
        view.addSubview(tableView)
        tableView.snp.makeConstraints { x in
            x.edges.equalToSuperview()
        }
        updateBar()
        applySnapshot()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // once: the log page leaves back to this one
        if work == nil {
            start()
        }
    }

    // MARK: - Work

    private func start() {
        state = .running
        fraction = nil
        transfer = nil
        enter(.repositories)
        updateBar()
        work = Task { [weak self] in
            // the page stays until this ends, so it is held for as long
            guard let self else { return }
            let failure = await carryOut()
            // the queue has it from here
            guard !Task.isCancelled else { return }
            state = failure.map { .failed($0) } ?? .succeeded
            if let failure {
                Dog.shared.join("Bootstrap", "installation stopped: \(failure)", level: .error)
            }
            title = failure == nil ? String(localized: "Completed") : String(localized: "Failed")
            updateBar()
            applySnapshot()
            UIAccessibility.post(
                notification: .announcement,
                argument: failure ?? String(localized: "Operation completed.")
            )
            if failure == nil {
                await DefaultPasswordAlert.presentIfNeeded(over: navigationController ?? self)
            }
        }
    }

    /// Every way off the page asks about the default password first. A change
    /// the user started and did not finish leaves the page up.
    private func close(_ leave: @escaping () -> Void) {
        guard closing == nil else { return }
        closing = Task { [weak self] in
            // the warning after the installation comes before this one
            await self?.work?.value
            guard let self else { return }
            let isAnswered = await DefaultPasswordAlert.presentIfNeeded(over: navigationController ?? self)
            closing = nil
            if isAnswered {
                leave()
            }
        }
    }

    private func enter(_ next: Step) {
        step = next
        fraction = nil
        title = String(localized: "Installing")
        applySnapshot()
    }

    /// Every step in order. Why it stopped, or nil once the device has all
    /// the manifest asks for.
    private func carryOut() async -> String? {
        guard !BootstrapSetup.missingPackages(of: manifest).isEmpty else { return nil }
        if let failure = await BootstrapSetup.queueMissingPackages(of: manifest) {
            return failure
        }
        enter(.download)
        let queue = PackageQueue.shared
        while let plan = queue.plan, queue.blocked == nil {
            guard !BootstrapSetup.needsReview(plan, of: manifest) else {
                work?.cancel()
                InterfaceHostController.enclosing(self)?.openQueue()
                return nil
            }
            if let failure = await download(plan) {
                return failure
            }
            // a repository written meanwhile has the queue solved again, and
            // the new plan's files are waited for as well
            if queue.plan?.id == plan.id {
                return await install(plan)
            }
        }
        return queue.blocked ?? String(localized: "Unable to prepare this operation. Try again.")
    }

    private func download(_ plan: ResolutionPlan) async -> String? {
        let packages = plan.install.filter { $0.localFileURL == nil }
        let failure = await Downloads.shared.awaitFiles(of: packages, in: plan.id) { [weak self] in
            self?.measure(packages)
        }
        measure(packages)
        return failure
    }

    private func measure(_ packages: [Package]) {
        let statuses = packages.compactMap { Downloads.shared.status(for: $0.obtainDownloadLink()) }
        guard statuses.count == packages.count else { return }
        let total = statuses.map(\.totalBytes).reduce(0, +)
        // a small file is here before its progress was ever reported
        let completed = min(statuses.map { $0.file == nil ? $0.completedBytes : $0.totalBytes }.reduce(0, +), total)
        transfer = (completed, total, statuses.map(\.bytesPerSecond).reduce(0, +))
        fraction = total > 0 ? Double(completed) / Double(total) : nil
        applySnapshot()
    }

    private func install(_ plan: ResolutionPlan) async -> String? {
        enter(.install)
        let payload = await Installer.shared.createOperationPayload(
            plan: plan,
            // every file is placed before any script runs, as the queue page
            // offers first where there is no dpkg
            bootstrapInstall: !QueueInstallChecks.hasDpkg(plan)
        )
        guard let payload, !payload.transaction.stages.isEmpty else {
            // staging said why in the report when it could
            let report = PackageActionReport.shared.allAvailable()
            return report.isEmpty ? String(localized: "Unable to prepare this operation. Try again.") : report
        }
        let monitor = Installer.shared.beginOperation(operation: payload)
        self.monitor = monitor
        progress = monitor.$packages
            .removeDuplicates()
            .throttle(for: .milliseconds(100), scheduler: DispatchQueue.main, latest: true)
            .sink { [weak self] packages in
                guard let self, state == .running, !packages.states.isEmpty else { return }
                fraction = packages.states.values.map(\.fraction).reduce(0, +) / Double(packages.states.count)
                applySnapshot()
            }
        let outcome = await monitor.finished
        progress = nil
        changedTweaks = changedTweaks || monitor.changedTweaks
        if case let .failed(reason) = outcome {
            return reason
        }
        return nil
    }

    /// Asks the owner again, as Try Again does on the operation page.
    private func retry() {
        guard closing == nil else { return }
        navigationItem.rightBarButtonItems?.first?.isEnabled = false
        Task { [weak self] in
            let confirmed = await OperationConfirmation.confirm()
            guard let self else { return }
            if confirmed, closing == nil {
                start()
            } else {
                updateBar()
            }
        }
    }

    // MARK: - Content

    /// Only a page that has stopped has a way out.
    private func updateBar() {
        let ending = monitor?.ending(followingTweakChange: changedTweaks) ?? .close
        let close = UIBarButtonItem(
            image: UIImage(systemName: "xmark"),
            primaryAction: UIAction { [weak self] _ in
                self?.close { self?.dismiss(animated: true) }
            }
        ).then { $0.accessibilityLabel = String(localized: "Close") }
        let ended = monitor.map { closingButton(of: $0, ending: ending) { [weak self] leave in self?.close(leave) } }
        switch state {
        case .running:
            navigationItem.leftBarButtonItems = []
            navigationItem.rightBarButtonItems = [UIBarButtonItem(customView: spinner), menuItem]
        case .succeeded:
            navigationItem.leftBarButtonItems = []
            navigationItem.rightBarButtonItems = [ended ?? close, menuItem]
        case .failed:
            // one that changed the tweaks or this app closes as it would have
            let changed = ending == .close ? nil : ended
            navigationItem.leftBarButtonItems = [changed ?? close]
            navigationItem.rightBarButtonItems = [
                UIBarButtonItem(
                    title: String(localized: "Try Again"),
                    primaryAction: UIAction(title: String(localized: "Try Again")) { [weak self] _ in self?.retry() }
                ),
                menuItem,
            ]
        }
    }

    private func applySnapshot() {
        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.transfer, .steps])
        snapshot.appendItems([.downloaded, .speed], toSection: .transfer)
        snapshot.appendItems(Step.allCases.map(Row.step), toSection: .steps)
        if case let .failed(reason) = state {
            snapshot.appendSections([.failure])
            snapshot.appendItems([.failure(reason)], toSection: .failure)
        }
        snapshot.reconfigureItems(survivingFrom: dataSource.snapshot())
        dataSource.apply(snapshot, animatingDifferences: view.shouldAnimateDiff)
    }

    private func title(of step: Step) -> String {
        switch step {
        case .repositories: String(localized: "Add Repositories")
        case .download: String(localized: "Download")
        case .install: String(localized: "Install")
        }
    }

    private func progress(of step: Step) -> BootstrapStepCell.Progress {
        if state == .succeeded || step.rawValue < self.step.rawValue {
            return .done
        }
        guard step == self.step else { return .waiting }
        return state == .running ? .running(fraction) : .failed
    }

    private func value(
        _ title: String,
        _ detail: String?,
        in table: UITableView,
        at indexPath: IndexPath
    ) -> UITableViewCell {
        let cell = table.dequeueReusableCell(withIdentifier: "row", for: indexPath)
        var content = UIListContentConfiguration.valueCell()
        content.text = title
        content.secondaryText = detail ?? "—"
        // the digits change several times a second and must not shift the text
        content.secondaryTextProperties.font = .monospacedDigit(.body)
        cell.contentConfiguration = content
        return cell
    }
}
