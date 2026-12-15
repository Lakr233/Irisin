import MarkdownParser

/// Serializes table rows as Markdown or RFC 4180 CSV (UTF-8 with BOM).
@MainActor
enum TableExport {
    static func plainText(_ cell: NSAttributedString) -> String {
        let result = NSMutableAttributedString(attributedString: cell)
        var replacements: [(NSRange, String)] = []
        result.enumerateAttribute(.litextAttachment, in: NSRange(location: 0, length: result.length)) { value, range, _ in
            if let attachment = value as? TextLabel.Attachment {
                replacements.append((range, attachment.attributedStringRepresentation().string))
            }
        }
        for (range, text) in replacements.reversed() {
            result.replaceCharacters(in: range, with: text)
        }
        return result.string
    }

    nonisolated static func markdownSource(_ nodes: [MarkdownInlineNode]) -> String {
        nodes.reduce(into: "") { $0 += markdownSource($1, after: $0.last) }
    }

    private nonisolated static func markdownSource(_ node: MarkdownInlineNode, after previous: Character?) -> String {
        let delim: Character = previous == "*" ? "_" : "*"
        func wrapped(_ marker: String, _ children: [MarkdownInlineNode]) -> String {
            children.reduce(into: marker) { $0 += markdownSource($1, after: $0.last) } + marker
        }
        switch node {
        case let .text(text): return escapedText(text)
        case .softBreak: return " "
        case .lineBreak: return "\n"
        case let .code(code):
            let run = code.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
            let fence = String(repeating: "`", count: run + 1)
            let spaced = code.hasPrefix(" ") && code.hasSuffix(" ") && code.contains { $0 != " " }
            let pad = code.hasPrefix("`") || code.hasSuffix("`") || spaced ? " " : ""
            return fence + pad + code + pad + fence
        case let .html(html): return html
        case let .emphasis(children): return wrapped(String(delim), children)
        case let .strong(children): return wrapped(String(repeating: delim, count: 2), children)
        case let .strikethrough(children): return wrapped("~~", children)
        case let .link(dest, children): return "[" + markdownSource(children) + "](" + linkDestination(dest) + ")"
        case let .image(src, children): return "![" + markdownSource(children) + "](" + linkDestination(src) + ")"
        }
    }

    private nonisolated static func linkDestination(_ destination: String) -> String {
        var depth = 0, balanced = true
        for ch in destination {
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1; if depth < 0 {
                    balanced = false
                }
            }
        }
        let needsBrackets = !balanced || depth != 0 || destination.isEmpty || destination.contains { $0.isWhitespace || $0 == "<" || $0 == ">" }
        let chars = Array(destination)
        var out = ""
        for (i, ch) in chars.enumerated() {
            if ch == "\\" {
                let next = chars.indices.contains(i + 1) ? chars[i + 1] : nil
                if next.map({ $0.isASCII && ($0.isPunctuation || $0.isSymbol) }) ?? true {
                    out.append("\\")
                }
            } else if needsBrackets, ch == "<" || ch == ">" {
                out.append("\\")
            }
            out.append(ch)
        }
        return needsBrackets ? "<" + out + ">" : out
    }

    private nonisolated static func escapedText(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        for (i, ch) in chars.enumerated() {
            switch ch {
            case "\\": out += "&#92;"; continue
            case "[": out += "&#91;"; continue
            case "]": out += "&#93;"; continue
            default: break
            }
            let next = chars.dropFirst(i + 1)
            let needsEscape: Bool
            switch ch {
            case "*", "_", "`", "~": needsEscape = true
            case "&":
                let len = next.prefix { $0.isLetter || $0.isNumber || $0 == "#" }.count
                needsEscape = len > 0 && next.dropFirst(len).first == ";"
            case "<": needsEscape = next.first.map { $0.isLetter || "/!?".contains($0) } ?? false
            default: needsEscape = false
            }
            if needsEscape {
                out.append("\\")
            }
            out.append(ch)
        }
        return out
    }

    static func markdown(rows: [[String]], alignments: [RawTableColumnAlignment]) -> String {
        let cols = max(rows.map(\.count).max() ?? 0, alignments.count)
        let delimiters = (0 ..< cols).map { col -> String in
            switch alignments.indices.contains(col) ? alignments[col] : .none {
            case .left: ":---"
            case .center: ":---:"
            case .right: "---:"
            case .none: "---"
            }
        }
        var lines = rows.map { row in
            let padded = row + Array(repeating: "", count: max(0, cols - row.count))
            return "| " + padded.map {
                $0.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\r\n", with: "<br>").replacingOccurrences(of: "\n", with: "<br>")
            }.joined(separator: " | ") + " |"
        }
        lines.insert("| " + delimiters.joined(separator: " | ") + " |", at: min(1, lines.count))
        return lines.joined(separator: "\n")
    }

    static func csv(rows: [[String]]) -> String {
        rows.map { row in
            row.map { field in
                field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline })
                    ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
            }.joined(separator: ",")
        }.joined(separator: "\r\n") + (rows.isEmpty ? "" : "\r\n")
    }

    static func csvData(rows: [[String]]) -> Data {
        Data([0xEF, 0xBB, 0xBF]) + Data(csv(rows: rows).utf8)
    }
}
