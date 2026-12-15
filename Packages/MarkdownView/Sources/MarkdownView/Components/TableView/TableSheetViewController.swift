@MainActor
enum TableSheetPresenter {
    static func present(_ tableView: TableView) {
        SheetPresenter.present(TableSheetViewController(content: TableSheetContent(tableView)), from: tableView, style: .pageSheet)
    }
}

final class TableSheetViewController: UIViewController, UICollectionViewDelegate, TextLabelViewDelegate {
    private typealias DataSource = UICollectionViewDiffableDataSource<Int, TableSheetItem>
    private typealias Snapshot = NSDiffableDataSourceSnapshot<Int, TableSheetItem>

    let model: TableSheetModel
    private let content: TableSheetContent, layout: TableSheetLayout
    private(set) lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private var dataSource: DataSource?, fittedViewport: CGSize = .zero
    private(set) var sort: TableSort?, order: [Int]

    init(content: TableSheetContent) {
        self.content = content
        model = TableSheetModel(content: content, metrics: .compact)
        order = model.order(for: nil)
        layout = TableSheetLayout(table: content.theme.table)
        super.init(nibName: nil, bundle: nil)
        title = TableTitleText.table
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        collectionView.backgroundColor = .clear
        collectionView.alwaysBounceVertical = true
        collectionView.isDirectionalLockEnabled = true
        collectionView.delegate = self
        collectionView.frame = view.bounds
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(collectionView)

        let reg = UICollectionView.CellRegistration<TableSheetCell, TableSheetItem> { [weak self] cell, _, item in self?.configure(cell, for: item) }
        dataSource = DataSource(collectionView: collectionView) { cv, ip, item in cv.dequeueConfiguredReusableCell(using: reg, for: ip, item: item) }
        dataSource?.apply(snapshot(), animatingDifferences: false)
        navigationItem.rightBarButtonItem = .sheetMenu(content.menuActions(from: { [weak self] in self?.view }, close: { [weak self] in self?.dismiss(animated: true) }))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let insets = collectionView.adjustedContentInset
        let viewport = CGSize(width: collectionView.bounds.width - insets.left - insets.right, height: collectionView.bounds.height)
        guard viewport.width > 0, viewport.width != fittedViewport.width else { return }
        fittedViewport = viewport
        let edge = max(0, systemMinimumLayoutMargins.leading - model.metrics.horizontalCellPadding)
        let edgeChanged = edge != layout.edgeInset
        layout.edgeInset = edge
        layout.geometry = geometry(viewportWidth: viewport.width)
        if edgeChanged, var snap = dataSource?.snapshot() {
            snap.reconfigureItems(snap.itemIdentifiers)
            dataSource?.apply(snap, animatingDifferences: false)
        }
    }

    private func snapshot() -> Snapshot {
        var snap = Snapshot()
        let cols = 0 ..< model.columnCount
        for row in [TableSheetItem.headerRow] + order {
            snap.appendSections([row])
            snap.appendItems(cols.map { TableSheetItem(row: row, column: $0) }, toSection: row)
        }
        return snap
    }

    private func configure(_ cell: TableSheetCell, for item: TableSheetItem) {
        let isHeader = item.row == TableSheetItem.headerRow
        guard let src = isHeader ? model.header[safe: item.column] : model.body[safe: item.row]?[safe: item.column] else { return }
        let pad = model.metrics.horizontalCellPadding, edge = layout.edgeInset
        let sym = isHeader && sort?.column == item.column ? (sort?.direction == .ascending ? TableSymbol.sortAscending : TableSymbol.sortDescending) : nil
        cell.configure(.init(
            text: src.text, textHeight: src.textHeight, maximumTextWidth: model.maximumTextWidth(isHeader: isHeader),
            isHeader: isHeader, sortSymbol: sym,
            leadingInset: pad + (item.column == 0 ? edge : 0),
            trailingInset: pad + (item.column == model.columnCount - 1 ? edge : 0),
            theme: content.theme
        ))
        cell.label.delegate = isHeader ? nil : self
    }

    private func geometry(viewportWidth: CGFloat) -> TableSheetGeometry {
        TableSheetGeometry(
            columnWidths: TableSheetGeometry.columnWidths(natural: model.naturalWidths, viewportWidth: viewportWidth, edgeInset: layout.edgeInset),
            rowHeights: model.rowHeights(in: order)
        )
    }

    func collectionView(_: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        indexPath.section == 0
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        applySort(TableSort.next(afterTapping: indexPath.item, current: sort))
    }

    func applySort(_ newSort: TableSort?, animated: Bool = true) {
        sort = newSort
        order = model.order(for: newSort)
        if animated {
            UISelectionFeedbackGenerator().selectionChanged()
        }
        var next = snapshot()
        next.reconfigureItems(next.itemIdentifiers(inSection: TableSheetItem.headerRow))
        let apply = {
            if self.fittedViewport.width > 0 {
                self.layout.geometry = self.geometry(viewportWidth: self.fittedViewport.width)
            }
            self.dataSource?.apply(next, animatingDifferences: animated)
        }
        if animated {
            apply()
        } else {
            UIView.performWithoutAnimation(apply)
        }
    }

    func textLabelView(_: TextLabelView, didChangeSelection _: NSRange?) {}
    func textLabelView(_: TextLabelView, didDragSelectionAt _: CGPoint) {}
    func textLabelView(_ label: TextLabelView, didTapHighlightRegion highlightRegion: TextLabel.HighlightRegion, at location: CGPoint) {
        highlightRegion.dispatchLink(to: content.linkHandler, from: label, in: view, at: location)
    }
}

struct TableSheetItem: Hashable { static let headerRow = -1; let row: Int, column: Int }

final class TableSheetLayout: UICollectionViewLayout {
    static let stripeKind = "TableSheetStripe", separatorKind = "TableSheetSeparator"
    var geometry: TableSheetGeometry = .empty {
        didSet {
            if geometry != oldValue {
                invalidateLayout()
            }
        }
    }

    var edgeInset: CGFloat = 0
    private let table: MarkdownTheme.Table

    init(table: MarkdownTheme.Table) {
        self.table = table
        super.init()
        register(TableSheetDecorationView.self, forDecorationViewOfKind: Self.stripeKind)
        register(TableSheetDecorationView.self, forDecorationViewOfKind: Self.separatorKind)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var collectionViewContentSize: CGSize {
        geometry.contentSize
    }

    private var viewportTop: CGFloat {
        collectionView.map { $0.contentOffset.y + $0.adjustedContentInset.top } ?? 0
    }

    private var hairline: CGFloat {
        1 / max(1, collectionView?.traitCollection.displayScale ?? 2)
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        guard geometry.rowCount > 0 else { return [] }
        let cols = geometry.columns(in: rect)
        var attrs: [UICollectionViewLayoutAttributes] = []
        for row in geometry.bodyRows(in: rect) {
            for col in cols {
                attrs.append(cellAttributes(row: row, column: col))
            }
            if row % 2 == 0 {
                attrs.append(decorationAttributes(kind: Self.stripeKind, row: row))
            }
            attrs.append(decorationAttributes(kind: Self.separatorKind, row: row))
        }
        for col in cols {
            attrs.append(cellAttributes(row: 0, column: col))
        }
        return attrs
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        indexPath.section < geometry.rowCount && indexPath.item < geometry.columnCount ? cellAttributes(row: indexPath.section, column: indexPath.item) : nil
    }

    override func layoutAttributesForDecorationView(ofKind kind: String, at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        indexPath.section > 0 && indexPath.section < geometry.rowCount ? decorationAttributes(kind: kind, row: indexPath.section) : nil
    }

    override func shouldInvalidateLayout(forBoundsChange _: CGRect) -> Bool {
        true
    }

    override func invalidationContext(forBoundsChange newBounds: CGRect) -> UICollectionViewLayoutInvalidationContext {
        let ctx = super.invalidationContext(forBoundsChange: newBounds)
        if let cv = collectionView, newBounds.size == cv.bounds.size {
            ctx.invalidateItems(at: (0 ..< geometry.columnCount).map { IndexPath(item: $0, section: 0) })
        }
        return ctx
    }

    private func cellAttributes(row: Int, column: Int) -> UICollectionViewLayoutAttributes {
        let attr = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: column, section: row))
        attr.frame = row == 0 ? geometry.headerFrame(column: column, viewportTop: viewportTop) : geometry.frame(row: row, column: column)
        attr.zIndex = row == 0 ? 2 : 1
        return attr
    }

    private func decorationAttributes(kind: String, row: Int) -> TableSheetDecorationAttributes {
        let attr = TableSheetDecorationAttributes(forDecorationViewOfKind: kind, with: IndexPath(item: 0, section: row))
        let r = geometry.rowFrame(row), isStripe = kind == Self.stripeKind
        attr.frame = isStripe ? r : CGRect(x: r.minX, y: r.maxY - hairline, width: r.width, height: hairline)
        attr.color = isStripe ? table.stripeCellBackgroundColor : table.borderColor
        attr.zIndex = 0
        return attr
    }
}

final class TableSheetDecorationAttributes: UICollectionViewLayoutAttributes {
    var color: UIColor = .clear
    override func copy(with zone: NSZone? = nil) -> Any {
        let c = super.copy(with: zone)
        (c as? TableSheetDecorationAttributes)?.color = color
        return c
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? TableSheetDecorationAttributes)?.color == color && super.isEqual(object)
    }
}

final class TableSheetDecorationView: UICollectionReusableView {
    override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        backgroundColor = (layoutAttributes as? TableSheetDecorationAttributes)?.color
    }
}

final class TableSheetCell: UICollectionViewCell {
    struct Configuration {
        let text: NSAttributedString, textHeight: CGFloat, maximumTextWidth: CGFloat, isHeader: Bool
        let sortSymbol: String?, leadingInset: CGFloat, trailingInset: CGFloat, theme: MarkdownTheme
    }

    let label = MarkdownTextLabelView()
    private let glyphView = UIImageView(), headerBackground = UIView(), headerSeparator = UIView()
    private var configuration: Configuration?

    override init(frame: CGRect) {
        super.init(frame: frame)
        headerBackground.isHidden = true
        headerSeparator.isHidden = true
        label.backgroundColor = .clear
        glyphView.contentMode = .center
        glyphView.tintColor = .secondaryLabel
        [headerBackground, label, glyphView, headerSeparator].forEach { contentView.addSubview($0) }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(_ config: Configuration) {
        configuration = config
        let table = config.theme.table
        if label.preferredMaxLayoutWidth != config.maximumTextWidth {
            label.preferredMaxLayoutWidth = config.maximumTextWidth
        }
        if !label.attributedText.isEqual(to: config.text) {
            label.attributedText = config.text
        }
        label.isSelectable = !config.isHeader
        label.isUserInteractionEnabled = !config.isHeader
        label.selectionBackgroundColor = config.theme.colors.selectionBackground
        backgroundColor = config.isHeader ? .systemBackground : .clear
        headerBackground.isHidden = !config.isHeader
        headerBackground.backgroundColor = table.headerBackgroundColor
        headerSeparator.isHidden = !config.isHeader
        headerSeparator.backgroundColor = table.borderColor
        glyphView.image = config.sortSymbol.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: TableHeaderAccessory.glyphSize - 2, weight: .semibold))
        }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let config = configuration else { return }
        let bounds = contentView.bounds, minX = config.leadingInset, maxX = max(minX, bounds.width - config.trailingInset)
        let slot = TableHeaderSlot(columnFrame: CGRect(x: minX, y: 0, width: maxX - minX, height: bounds.height), horizontalPadding: 0, accessoryWidth: config.isHeader ? TableHeaderAccessory.width : 0)
        label.frame = CGRect(x: slot.textFrame.minX, y: (bounds.height - config.textHeight) / 2, width: slot.textFrame.width, height: config.textHeight)
        glyphView.frame = slot.glyphFrame
        headerBackground.frame = bounds
        let hairline = 1 / max(1, traitCollection.displayScale)
        headerSeparator.frame = CGRect(x: 0, y: bounds.height - hairline, width: bounds.width, height: hairline)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        label.delegate = nil
        label.selectionRange = nil
    }
}
