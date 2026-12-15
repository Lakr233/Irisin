import Foundation

func specializeBlocks(_ nodes: [MarkdownBlockNode]) -> [MarkdownBlockNode] {
    guard nodes.contains(where: {
        switch $0 {
        case .blockquote, .bulletedList, .numberedList, .taskList: true
        case .codeBlock, .paragraph, .heading, .table, .thematicBreak: false
        }
    }) else { return nodes }

    return nodes.flatMap { node -> [MarkdownBlockNode] in
        switch node {
        case let .blockquote(children): [.blockquote(children: flattenBlockquoteChildren(children))]
        case let .bulletedList(isTight, items):
            splitList(node, items: items, children: \.children, rebuild: { RawListItem(children: $1) }) { items, _ in
                .bulletedList(isTight: isTight, items: items)
            }
        case let .numberedList(isTight, start, items):
            splitList(node, items: items, children: \.children, rebuild: { RawListItem(children: $1) }) { items, emitted in
                .numberedList(isTight: isTight, start: start + emitted, items: items)
            }
        case let .taskList(isTight, items):
            splitList(node, items: items, children: \.children, rebuild: { RawTaskListItem(isCompleted: $0.isCompleted, children: $1) }) { items, _ in
                .taskList(isTight: isTight, items: items)
            }
        default: [node]
        }
    }
}

private func containsLiftableBlock(in nodes: [MarkdownBlockNode]) -> Bool {
    nodes.contains { node in
        switch node {
        case .codeBlock, .table, .heading, .thematicBreak, .blockquote: true
        case let .bulletedList(_, items), let .numberedList(_, _, items): items.contains { containsLiftableBlock(in: $0.children) }
        case let .taskList(_, items): items.contains { containsLiftableBlock(in: $0.children) }
        case .paragraph: false
        }
    }
}

private func splitList<Item>(
    _ node: MarkdownBlockNode,
    items: [Item],
    children: (Item) -> [MarkdownBlockNode],
    rebuild: (Item, [MarkdownBlockNode]) -> Item,
    makeList: ([Item], Int) -> MarkdownBlockNode
) -> [MarkdownBlockNode] {
    guard items.contains(where: { containsLiftableBlock(in: children($0)) }) else { return [node] }
    var result: [MarkdownBlockNode] = [], current: [Item] = [], emitted = 0
    for item in items {
        let (sanitized, picks) = cherryPickChildren(children(item))
        current.append(rebuild(item, sanitized))
        if !picks.isEmpty {
            result.append(makeList(current, emitted))
            emitted += current.count
            current.removeAll(keepingCapacity: true)
            result.append(contentsOf: picks)
        }
    }
    if !current.isEmpty {
        result.append(makeList(current, emitted))
    }
    return result
}

private func cherryPickList<Item>(
    _ items: [Item],
    children: (Item) -> [MarkdownBlockNode],
    rebuild: (Item, [MarkdownBlockNode]) -> Item,
    into picks: inout [MarkdownBlockNode]
) -> [Item] {
    items.map { item in
        let (sanitized, childPicks) = cherryPickChildren(children(item))
        picks.append(contentsOf: childPicks)
        return rebuild(item, sanitized)
    }
}

private func cherryPickChildren(_ children: [MarkdownBlockNode]) -> ([MarkdownBlockNode], [MarkdownBlockNode]) {
    var sanitized: [MarkdownBlockNode] = [], picks: [MarkdownBlockNode] = []
    for child in children {
        switch child {
        case .codeBlock, .table, .heading, .thematicBreak: picks.append(child)
        case let .blockquote(nested): picks.append(.blockquote(children: flattenBlockquoteChildren(nested)))
        case let .bulletedList(isTight, items):
            sanitized.append(.bulletedList(isTight: isTight, items: cherryPickList(items, children: \.children, rebuild: { RawListItem(children: $1) }, into: &picks)))
        case let .numberedList(isTight, start, items):
            sanitized.append(.numberedList(isTight: isTight, start: start, items: cherryPickList(items, children: \.children, rebuild: { RawListItem(children: $1) }, into: &picks)))
        case let .taskList(isTight, items):
            sanitized.append(.taskList(isTight: isTight, items: cherryPickList(items, children: \.children, rebuild: { RawTaskListItem(isCompleted: $0.isCompleted, children: $1) }, into: &picks)))
        case .paragraph: sanitized.append(child)
        }
    }
    return (sanitized, picks)
}

private func flattenBlockquoteChildren(_ children: [MarkdownBlockNode]) -> [MarkdownBlockNode] {
    children.flatMap { child -> [MarkdownBlockNode] in
        switch child {
        case let .paragraph(content), let .heading(_, content): [.paragraph(content: content)]
        case let .codeBlock(_, content): [.paragraph(content: [.text(content)])]
        case let .blockquote(nested): flattenBlockquoteChildren(nested)
        case let .bulletedList(_, items), let .numberedList(_, _, items): items.flatMap { flattenBlockquoteChildren($0.children) }
        case let .taskList(_, items): items.flatMap { flattenBlockquoteChildren($0.children) }
        case let .table(_, rows): rows.flatMap { $0.cells.map { .paragraph(content: $0.content) } }
        case .thematicBreak: []
        }
    }
}
