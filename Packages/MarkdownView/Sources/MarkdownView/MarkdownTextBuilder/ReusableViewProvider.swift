import Foundation

/// Pool backed by a reversed array stack so `acquire()` is O(1) `popLast()` while preserving requested order.
@MainActor
private final class ObjectPool<T: Hashable> {
    private let factory: () -> T
    private var objects: [T] = []

    init(_ factory: @escaping () -> T) {
        self.factory = factory
    }

    func acquire() -> T {
        objects.popLast() ?? factory()
    }

    func stash(_ object: T) {
        objects.append(object)
    }

    func withdraw(_ object: T) -> Bool {
        guard let index = objects.lastIndex(of: object) else { return false }
        objects.remove(at: index)
        return true
    }

    func reorder(matching sequence: [T]) {
        var remaining = Set(objects)
        var ordered: [T] = []
        ordered.reserveCapacity(min(sequence.count, remaining.count))
        for item in sequence where remaining.remove(item) != nil {
            ordered.append(item)
        }
        objects = Array(remaining) + ordered.reversed()
    }
}

@MainActor
public final class ReusableViewProvider {
    private let codeViewPool = ObjectPool { CodeView(frame: .zero) }
    private let tableViewPool = ObjectPool { TableView(frame: .zero) }

    public init() {}

    func acquireCodeView() -> CodeView {
        codeViewPool.acquire()
    }

    func acquireTableView() -> TableView {
        tableViewPool.acquire()
    }

    func stash(_ view: UIView) {
        if let codeView = view as? CodeView {
            codeViewPool.stash(codeView)
        } else if let tableView = view as? TableView {
            tableViewPool.stash(tableView)
        } else {
            assertionFailure()
        }
    }

    func withdraw(_ view: UIView) -> Bool {
        if let codeView = view as? CodeView {
            return codeViewPool.withdraw(codeView)
        }
        if let tableView = view as? TableView {
            return tableViewPool.withdraw(tableView)
        }
        return false
    }

    func reorderViews(matching sequence: [UIView]) {
        codeViewPool.reorder(matching: sequence.compactMap { $0 as? CodeView })
        tableViewPool.reorder(matching: sequence.compactMap { $0 as? TableView })
    }
}
