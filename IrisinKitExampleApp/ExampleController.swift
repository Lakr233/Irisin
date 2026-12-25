import IrisinKit
import UIKit
import UniformTypeIdentifiers

/// The whole of what an app does to have Irisin in it: name three
/// directories, start, present, and read what is installed.
final class ExampleController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case actions, plugins, log

        var title: String {
            switch self {
            case .actions: "Irisin"
            case .plugins: "Installed Plugins"
            case .log: "Hooks"
            }
        }
    }

    private var session: IrisinSession?
    private var status = "Starting…"
    private var log: [String] = []

    init() {
        super.init(style: .insetGrouped)
        title = "IrisinKit Example"
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationController?.navigationBar.prefersLargeTitles = true
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        Task { await start() }
    }

    // MARK: - Irisin

    private func start() async {
        do {
            let files = FileManager.default
            let support = try files.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let caches = try files.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let configuration = IrisinConfiguration(
                documentsDirectory: support.appendingPathComponent("Irisin/Documents"),
                archivesDirectory: caches.appendingPathComponent("Irisin"),
                libraryDirectory: support.appendingPathComponent("Irisin/Library")
            )
            session = try await IrisinSession.start(configuration, hooks: makeHooks())
            status = "Ready"
        } catch {
            status = error.localizedDescription
        }
        tableView.reloadData()
    }

    private func makeHooks() -> IrisinHooks {
        var hooks = IrisinHooks()
        hooks.willBeginTransaction = { [weak self] transaction in
            self?.note("Will install \(transaction.installing), remove \(transaction.removing)")
        }
        hooks.didEndTransaction = { [weak self] result in
            self?.note("\(result.succeeded ? "Succeeded" : "Failed"), plugins changed: \(result.injectionChanged)")
        }
        hooks.reloadHomeScreen = { [weak self] in self?.note("Reload Home Screen") }
        hooks.rebuildIconCache = { [weak self] in self?.note("Rebuild Icons") }
        hooks.restartProcesses = { [weak self] names in self?.note("Restart \(names.joined(separator: ", "))") }
        return hooks
    }

    private func note(_ line: String) {
        log.append(line)
        tableView.reloadData()
    }

    private func openPackage() {
        let types = [UTType(filenameExtension: "deb") ?? .data]
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    // MARK: - Table

    override func numberOfSections(in _: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_: UITableView, titleForHeaderInSection section: Int) -> String? {
        Section(rawValue: section)?.title
    }

    override func tableView(_: UITableView, titleForFooterInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .actions: status
        case .plugins: session.map { "Generation \($0.injection.generation)" }
        default: nil
        }
    }

    override func tableView(_: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .actions: session == nil ? 0 : 2
        case .plugins: session?.injection.plugins.count ?? 0
        case .log: log.count
        case nil: 0
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var content = UIListContentConfiguration.subtitleCell()
        switch Section(rawValue: indexPath.section) {
        case .actions:
            content.text = indexPath.row == 0 ? "Open Irisin" : "Open Package…"
            content.textProperties.color = .tintColor
        case .plugins:
            guard let plugin = session?.injection.plugins[indexPath.row] else { break }
            content.text = plugin.library.lastPathComponent
            let processes = (plugin.filter?.bundles ?? []) + (plugin.filter?.executables ?? [])
            content.secondaryText = ([plugin.package, plugin.packageVersion].compactMap(\.self) + processes)
                .joined(separator: ", ")
        case .log:
            content.text = log[indexPath.row]
        case nil:
            break
        }
        cell.contentConfiguration = content
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard Section(rawValue: indexPath.section) == .actions else { return }
        if indexPath.row == 0 {
            session?.present(from: self)
        } else {
            openPackage()
        }
    }
}

extension ExampleController: UIDocumentPickerDelegate {
    func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let file = urls.first else { return }
        session?.open(package: file, from: self)
    }
}
