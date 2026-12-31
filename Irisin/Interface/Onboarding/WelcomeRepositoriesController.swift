//
//  WelcomeRepositoriesController.swift
//  Irisin
//
//  The second page of onboarding: the repositories most people start from
//  on this bootstrap (`RecommendedRepositories`, none when the bundle has
//  no list), each with its own Add, as on the add sheet, and a row
//  that opens the add sheet for any other. Its button is Add All, over Not
//  Now, while one of them is not added, and Next once they all are. Every way
//  leads to the caution page, which finishes.
//

import AptRepository
import Combine
import Dog
import SnapKit
import Then
import UIKit

class WelcomeRepositoriesController: UIViewController, UITableViewDelegate {
    nonisolated enum Section: Hashable {
        /// No rows: the note on what a repository is, over everything.
        case notice
        case recommended
        case more
    }

    nonisolated enum Row: Hashable {
        case source(String)
        case addMore
    }

    private let onFinish: () -> Void
    /// Empty when the bundle has no list for this bootstrap, and then the
    /// page has no recommended section.
    private let lines = RecommendedRepositories.lines
    private var previews: [String: RepositoryAddCandidateCell.Preview] = [:]
    private var registered = Set(RepositoryCenter.default.obtainRepositoryUrls())
    private var cancellables: Set<AnyCancellable> = []
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private lazy var actionBar = WelcomeActionBar(
        title: actionTitle,
        secondaryTitle: offersAddAll ? String(localized: "Not Now") : nil,
        action: { [weak self] in self?.addAllAndContinue() },
        secondaryAction: { [weak self] in self?.skip() }
    )

    private lazy var dataSource = UITableViewDiffableDataSource<Section, Row>(
        tableView: tableView
    ) { [unowned self] tableView, indexPath, row in
        switch row {
        case let .source(line):
            let cell = tableView
                .dequeueReusableCell(withIdentifier: "candidate", for: indexPath) as! RepositoryAddCandidateCell
            let added = RepositorySource(line: line).map { registered.contains($0.url) } ?? false
            cell.configure(line: line, preview: previews[line] ?? .loading, added: added)
            cell.onAdd = { [weak self] in self?.add(line) }
            return cell
        case .addMore:
            let cell = tableView.dequeueReusableCell(withIdentifier: "action", for: indexPath)
            var content = cell.defaultContentConfiguration()
            content.text = String(localized: "Add More…")
            content.textProperties.color = .buttonNormal
            cell.contentConfiguration = content
            return cell
        }
    }

    init(onFinish: @escaping () -> Void) {
        self.onFinish = onFinish
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Add Repositories")
        view.backgroundColor = .groupedBackground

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
        tableView.register(RepositoryAddCandidateCell.self, forCellReuseIdentifier: "candidate")
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "action")
        tableView.register(RepositoryAddSectionHeaderView.self, forHeaderFooterViewReuseIdentifier: "recommended")
        tableView.dataSource = dataSource
        tableView.delegate = self

        var snapshot = NSDiffableDataSourceSnapshot<Section, Row>()
        snapshot.appendSections([.notice])
        if !lines.isEmpty {
            snapshot.appendSections([.recommended])
            snapshot.appendItems(lines.map { .source($0) }, toSection: .recommended)
        }
        snapshot.appendSections([.more])
        snapshot.appendItems([.addMore], toSection: .more)
        dataSource.apply(snapshot, animatingDifferences: false)

        // a row's own Add, and the add sheet's, which may add one listed here
        NotificationCenter.default.publisher(for: RepositoryCenter.registrationUpdate)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.registrationChanged() }
            .store(in: &cancellables)

        for line in lines {
            loadPreview(of: line)
        }
    }

    private func registrationChanged() {
        registered = Set(RepositoryCenter.default.obtainRepositoryUrls())
        reconfigure(lines)
        // Add All does not turn into Next as its page leaves
        guard navigationController?.topViewController === self else { return }
        updateActionBar()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        updateActionBar()
    }

    /// A source that does not answer is said so, and can still be added.
    private func loadPreview(of line: String) {
        guard let source = RepositorySource(line: line) else { return }
        Task { [weak self] in
            let info = await RepositoryCenter.default.preview(of: source)
            guard let self else { return }
            previews[line] = info.map { .loaded($0) } ?? .failed
            reconfigure([line])
        }
    }

    private func add(_ line: String) {
        guard let source = RepositorySource(line: line), !registered.contains(source.url) else { return }
        Dog.shared.join("Repository", "user added \(source.line)", level: .info)
        RepositoryCenter.default.registerRepository(source)
        registered.insert(source.url)
        reconfigure([line])
    }

    /// Add All adds every source not registered yet; Next finds none.
    private func addAllAndContinue() {
        for line in lines {
            add(line)
        }
        showNextPage()
    }

    /// Not Now. A manifest still to carry out has its packages in these
    /// repositories, so leaving them out is asked about once more.
    private func skip() {
        guard BootstrapSetup.pending != nil else { return showNextPage() }
        presentConfirmation(
            title: "Skip Adding Repositories?",
            message: "The base system may not install without them.",
            confirmTitle: "Add Repositories",
            cancelTitle: "Skip",
            onCancel: { [weak self] in self?.showNextPage() },
            onConfirm: { [weak self] in self?.addAllAndContinue() }
        )
    }

    private func showNextPage() {
        navigationController?.pushViewController(
            WelcomeController.pageAfterRepositories(onFinish: onFinish),
            animated: true
        )
    }

    private var offersAddAll: Bool {
        lines.contains { line in
            RepositorySource(line: line).map { !registered.contains($0.url) } ?? false
        }
    }

    private var actionTitle: String {
        offersAddAll ? String(localized: "Add All") : String(localized: "Next")
    }

    /// Add All and Not Now leave with the last source there was to add.
    private func updateActionBar() {
        actionBar.update(title: actionTitle, showsSecondary: offersAddAll)
    }

    private func reconfigure(_ lines: [String]) {
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(lines.map { .source($0) })
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    // MARK: - TABLE VIEW

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard dataSource.itemIdentifier(for: indexPath) == .addMore else { return }
        present(RepositoryAddController.sheet(), animated: true)
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        switch dataSource.sectionIdentifier(for: section) {
        case .notice:
            return WelcomeStyle.introduction(
                String(localized: "A repository can include apps, plugins, themes, and ringtones. Anyone can host one, and we cannot verify that its packages are safe.")
            )
        case .recommended:
            let header = tableView
                .dequeueReusableHeaderFooterView(withIdentifier: "recommended") as? RepositoryAddSectionHeaderView
            // Add All is the page's own button
            header?.configure(title: String(localized: "Recommended Repositories"), showsButton: false)
            return header
        default:
            return nil
        }
    }

    func tableView(_: UITableView, viewForFooterInSection section: Int) -> UIView? {
        switch dataSource.sectionIdentifier(for: section) {
        case .recommended:
            Self.footer("These repositories are widely used. We recommend starting here.")
        case .more:
            Self.footer("You can add more later in the app.")
        default:
            nil
        }
    }

    /// Footer text in the list's own style: the delegate's views, since the
    /// plain diffable data source has no titles.
    private static func footer(_ text: String.LocalizationValue) -> UIView {
        var configuration = UIListContentConfiguration.groupedFooter()
        configuration.text = String(resolving: text)
        return UITableViewHeaderFooterView().then { $0.contentConfiguration = configuration }
    }
}
