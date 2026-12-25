enum CodeFileName {
    private static let selfMapped = Set("sh fish c h cpp hpp swift kt java scala go rs zig py rb php lua r dart js jsx ts tsx html xml css scss vue json yaml toml ini sql graphql md dockerfile diff patch cs ps1 tex txt".split(separator: " ").map(String.init))
    private static let aliases = [
        "bash": "sh", "shell": "sh", "zsh": "sh", "c++": "cpp", "cc": "cpp", "objc": "m", "objective-c": "m", "objectivec": "m",
        "kotlin": "kt", "golang": "go", "rust": "rs", "python": "py", "ruby": "rb", "perl": "pl", "elixir": "ex", "haskell": "hs",
        "javascript": "js", "typescript": "ts", "yml": "yaml", "markdown": "md", "makefile": "mk", "csharp": "cs", "c#": "cs",
        "fsharp": "fs", "powershell": "ps1", "latex": "tex", "text": "txt", "plaintext": "txt",
    ]

    static func fileName(forLanguage language: String) -> String {
        let key = language.trimmingCharacters(in: .whitespaces).lowercased()
        return "code." + (aliases[key] ?? (selfMapped.contains(key) ? key : "txt"))
    }
}

struct CodeSheetContent {
    let title: String
    let code: NSAttributedString
    let text: String
    let fileName: String

    @MainActor
    init(_ codeView: CodeView) {
        let lang = codeView.language
        title = lang.isEmpty ? CodeSheetText.code : lang.prefix(1).uppercased() + lang.dropFirst()
        code = codeView.textView.attributedText
        text = codeView.content
        fileName = CodeFileName.fileName(forLanguage: lang)
    }

    @MainActor
    func menuActions(from view: @escaping () -> UIView?, close: @escaping () -> Void) -> SheetMenuActions {
        SheetMenuActions.export(copyText: text, data: Data(text.utf8), fileName: fileName, from: view, close: close)
    }
}

enum CodeSheetText {
    static var code: String {
        String(localized: "Code", bundle: MarkdownViewStrings.bundle, comment: "Title of a code block's sheet when it names no language.")
    }
}

@MainActor
enum SheetPresenter {
    static func present(_ controller: UIViewController, from source: UIView, style: UIModalPresentationStyle, mediumDetent: Bool = false) {
        guard let presenter = source.topPresentingViewController else { return }
        let nav = UINavigationController(rootViewController: controller)
        nav.modalPresentationStyle = style
        if mediumDetent, let sheet = nav.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(nav, animated: true)
    }
}

@MainActor
enum CodeSheetPresenter {
    static func present(_ codeView: CodeView) {
        SheetPresenter.present(CodeSheetViewController(content: CodeSheetContent(codeView)), from: codeView, style: .formSheet, mediumDetent: true)
    }
}

final class CodeSheetViewController: UIViewController {
    let textView = UITextView()
    private let content: CodeSheetContent

    init(content: CodeSheetContent) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
        title = content.title
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        textView.isEditable = false
        textView.isSelectable = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)
        textView.attributedText = content.code
        textView.frame = view.bounds
        textView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(textView)
        navigationItem.rightBarButtonItem = .sheetMenu(content.menuActions(from: { [weak self] in self?.view }, close: { [weak self] in self?.dismiss(animated: true) }))
    }
}
