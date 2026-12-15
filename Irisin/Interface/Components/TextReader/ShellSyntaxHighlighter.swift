//
//  ShellSyntaxHighlighter.swift
//  Irisin
//
//  Single-pass UTF-16 lexer for POSIX / bash / zsh / dash / ash / ksh
//  maintainer scripts. Avoids Swift Regex so the iOS 15 deployment floor
//  never links libswift_StringProcessing.dylib.
//

import Foundation
import UIKit

nonisolated enum ShellSyntaxHighlighter {
    nonisolated enum TokenKind: Equatable, Sendable {
        case comment
        case string
        case variable
        case keyword
        case property
        case function
        case number
        case `operator`
    }

    nonisolated struct Token: Equatable, Sendable {
        let range: NSRange
        let kind: TokenKind
    }

    /// Skip syntax highlighting past 256 KB so presenting huge texts stays instant.
    static let maximumHighlightedUTF16Length = 256 * 1024

    private static let keywords: Set<String> = [
        "if", "then", "else", "elif", "fi",
        "case", "esac", "for", "select", "while", "until", "do", "done", "in",
        "function", "time", "coproc", "[[", "]]", "{", "}",
    ]

    private static let commandIntroducerKeywords: Set<String> = [
        "if", "then", "else", "elif", "while", "until", "do", "time", "coproc", "{",
    ]

    private static let builtins: Set<String> = [
        "echo", "printf", "exit", "return", "export", "local", "readonly",
        "declare", "typeset", "unset", "set", "shift", "source", "eval", "exec",
        "trap", "test", "true", "false", "cd", "pwd", "read", "command", "type",
        "wait", "kill", "[", "]",
    ]

    private static let assignmentBuiltins: Set<String> = [
        "export", "local", "readonly", "declare", "typeset",
    ]

    static func tokenize(
        _ text: String,
        maxUTF16Length: Int = maximumHighlightedUTF16Length
    ) -> [Token] {
        let units = Array(text.utf16)
        let count = units.count
        guard count > 0, count <= maxUTF16Length else { return [] }

        var tokens: [Token] = []
        var index = 0
        var expectCommand = true
        var allowAssignment = false
        var inAssignmentValue = false
        var commandSubDepth = 0

        while index < count {
            let unit = units[index]

            // Newlines terminate simple commands and reset command position.
            if unit == 0x0A || unit == 0x0D {
                expectCommand = true
                allowAssignment = false
                inAssignmentValue = false
                index += 1
                continue
            }

            // Horizontal whitespace ends an assignment's RHS value.
            if unit == 0x20 || unit == 0x09 {
                if inAssignmentValue {
                    inAssignmentValue = false
                    if !allowAssignment {
                        expectCommand = true
                    }
                }
                index += 1
                continue
            }

            // Backslash-newline line continuation preserves command state.
            if unit == 0x5C, index + 1 < count {
                if units[index + 1] == 0x0A {
                    index += 2
                    continue
                }
                if units[index + 1] == 0x0D, index + 2 < count, units[index + 2] == 0x0A {
                    index += 3
                    continue
                }
            }

            // Comment from `#` at token boundary to end of line.
            if unit == 0x23 {
                let start = index
                while index < count, units[index] != 0x0A, units[index] != 0x0D {
                    index += 1
                }
                tokens.append(Token(range: NSRange(location: start, length: index - start), kind: .comment))
                continue
            }

            // Single-quoted string (no backslash escaping).
            if unit == 0x27 {
                let start = index
                index += 1
                while index < count, units[index] != 0x27 {
                    index += 1
                }
                if index < count {
                    index += 1
                }
                tokens.append(Token(range: NSRange(location: start, length: index - start), kind: .string))
                expectCommand = false
                continue
            }

            // Double-quoted string with embedded `$VAR` / `${...}` highlights.
            if unit == 0x22 {
                scanDoubleQuoted(units: units, index: &index, tokens: &tokens)
                expectCommand = false
                continue
            }

            // Backtick command substitution.
            if unit == 0x60 {
                let start = index
                index += 1
                while index < count {
                    if units[index] == 0x5C, index + 1 < count {
                        index += 2
                        continue
                    }
                    if units[index] == 0x60 {
                        index += 1
                        break
                    }
                    index += 1
                }
                tokens.append(Token(range: NSRange(location: start, length: index - start), kind: .string))
                expectCommand = false
                continue
            }

            // Dollar forms: `$'...'`, `$(`, `${...}`, `$VAR`, special `$0`–`$9`/`$@`/etc.
            if unit == 0x24 {
                if index + 1 < count, units[index + 1] == 0x27 {
                    // ANSI-C quoted string `$'...'`
                    let start = index
                    index += 2
                    while index < count {
                        if units[index] == 0x5C, index + 1 < count {
                            index += 2
                            continue
                        }
                        if units[index] == 0x27 {
                            index += 1
                            break
                        }
                        index += 1
                    }
                    tokens.append(Token(range: NSRange(location: start, length: index - start), kind: .string))
                    expectCommand = false
                    continue
                }

                if index + 1 < count, units[index + 1] == 0x28 {
                    tokens.append(Token(range: NSRange(location: index, length: 2), kind: .operator))
                    index += 2
                    commandSubDepth += 1
                    expectCommand = true
                    allowAssignment = false
                    inAssignmentValue = false
                    continue
                }

                if let end = scanVariableEnd(units: units, from: index) {
                    tokens.append(Token(range: NSRange(location: index, length: end - index), kind: .variable))
                    index = end
                    expectCommand = false
                    continue
                }

                index += 1
                expectCommand = false
                continue
            }

            // Operators and punctuation.
            if let op = scanOperator(units: units, from: index) {
                tokens.append(Token(range: NSRange(location: index, length: op.length), kind: .operator))
                index += op.length
                inAssignmentValue = false
                switch op.effect {
                case .startsCommand:
                    expectCommand = true
                    allowAssignment = false
                case .endsSubshell:
                    if commandSubDepth > 0 {
                        commandSubDepth -= 1
                        expectCommand = false
                    } else {
                        expectCommand = true
                        allowAssignment = false
                    }
                case .caseTerminator:
                    expectCommand = false
                    allowAssignment = false
                case .redirectionOrEquals:
                    break
                }
                continue
            }

            // Word: keyword, assignment, builtin, command, number, or plain argument.
            let wordStart = index
            var firstEquals: Int?
            while index < count {
                let current = units[index]
                if current == 0x5C, index + 1 < count, units[index + 1] != 0x0A, units[index + 1] != 0x0D {
                    index += 2
                    continue
                }
                if isWordDelimiter(current) {
                    break
                }
                if current == 0x3D, firstEquals == nil {
                    firstEquals = index
                }
                index += 1
            }

            // Guard against zero-length progress.
            if index == wordStart {
                index += 1
                continue
            }

            // Variable assignment (`NAME=value`) at command position or after export/local/etc.
            if expectCommand || allowAssignment,
               let eqIndex = firstEquals,
               eqIndex > wordStart,
               isIdentifier(units: units, start: wordStart, end: eqIndex)
            {
                tokens.append(Token(range: NSRange(location: wordStart, length: eqIndex - wordStart), kind: .property))
                tokens.append(Token(range: NSRange(location: eqIndex, length: 1), kind: .operator))
                index = eqIndex + 1
                expectCommand = false
                inAssignmentValue = true
                continue
            }

            let wordRange = NSRange(location: wordStart, length: index - wordStart)

            // File descriptor before redirection (e.g. `2>&1`).
            if index < count,
               units[index] == 0x3E || units[index] == 0x3C,
               isNumber(units: units, start: wordStart, end: index)
            {
                tokens.append(Token(range: wordRange, kind: .number))
                continue
            }

            if let asciiWord = asciiString(units: units, start: wordStart, end: index, maxLength: 10) {
                if keywords.contains(asciiWord) {
                    tokens.append(Token(range: wordRange, kind: .keyword))
                    expectCommand = commandIntroducerKeywords.contains(asciiWord)
                    if expectCommand {
                        allowAssignment = false
                    }
                    continue
                }

                if builtins.contains(asciiWord),
                   expectCommand || asciiWord == "[" || asciiWord == "]"
                {
                    tokens.append(Token(range: wordRange, kind: .function))
                    expectCommand = false
                    if assignmentBuiltins.contains(asciiWord) {
                        allowAssignment = true
                    }
                    continue
                }
            }

            if expectCommand {
                tokens.append(Token(range: wordRange, kind: .function))
                expectCommand = false
                continue
            }

            if isNumber(units: units, start: wordStart, end: index) {
                tokens.append(Token(range: wordRange, kind: .number))
            }
        }

        return tokens
    }

    // MARK: - Helpers

    private enum OperatorEffect {
        case startsCommand
        case endsSubshell
        case caseTerminator
        case redirectionOrEquals
    }

    private struct OperatorMatch {
        let length: Int
        let effect: OperatorEffect
    }

    private static func scanDoubleQuoted(
        units: [UInt16],
        index: inout Int,
        tokens: inout [Token]
    ) {
        let count = units.count
        var segmentStart = index
        index += 1 // opening `"`

        while index < count {
            let unit = units[index]
            if unit == 0x5C, index + 1 < count {
                index += 2
                continue
            }
            if unit == 0x22 {
                index += 1
                break
            }
            if unit == 0x24, let varEnd = scanVariableEnd(units: units, from: index) {
                if index > segmentStart {
                    tokens.append(Token(range: NSRange(location: segmentStart, length: index - segmentStart), kind: .string))
                }
                tokens.append(Token(range: NSRange(location: index, length: varEnd - index), kind: .variable))
                index = varEnd
                segmentStart = index
                continue
            }
            index += 1
        }

        if index > segmentStart {
            tokens.append(Token(range: NSRange(location: segmentStart, length: index - segmentStart), kind: .string))
        }
    }

    /// Scans `$VAR`, `${...}`, or single-character special parameters starting at `$`.
    private static func scanVariableEnd(units: [UInt16], from start: Int) -> Int? {
        let count = units.count
        let next = start + 1
        guard next < count else { return nil }
        let unit = units[next]

        // Braced expansion `${...}`
        if unit == 0x7B {
            var index = next + 1
            var depth = 1
            while index < count, depth > 0 {
                if units[index] == 0x5C, index + 1 < count {
                    index += 2
                    continue
                }
                if units[index] == 0x7B {
                    depth += 1
                } else if units[index] == 0x7D {
                    depth -= 1
                }
                index += 1
            }
            return index
        }

        // Identifier `$NAME`
        if isIdentifierStart(unit) {
            var index = next + 1
            while index < count, isIdentifierContinue(units[index]) {
                index += 1
            }
            return index
        }

        // Positional / special parameters `$0`–`$9`, `$@`, `$*`, `$#`, `$?`, `$-`, `$$`, `$!`
        if isDigit(unit) || isSpecialParameter(unit) {
            return next + 1
        }

        return nil
    }

    private static func scanOperator(units: [UInt16], from index: Int) -> OperatorMatch? {
        let count = units.count
        let first = units[index]
        let second: UInt16? = index + 1 < count ? units[index + 1] : nil
        let third: UInt16? = index + 2 < count ? units[index + 2] : nil

        if first == 0x3C, second == 0x3C, third == 0x3C {
            return OperatorMatch(length: 3, effect: .redirectionOrEquals)
        }
        if first == 0x7C, second == 0x7C {
            return OperatorMatch(length: 2, effect: .startsCommand)
        }
        if first == 0x26, second == 0x26 {
            return OperatorMatch(length: 2, effect: .startsCommand)
        }
        if first == 0x3B, second == 0x3B {
            return OperatorMatch(length: 2, effect: .caseTerminator)
        }
        if (first == 0x3E && (second == 0x3E || second == 0x26))
            || (first == 0x3C && (second == 0x3C || second == 0x26))
        {
            return OperatorMatch(length: 2, effect: .redirectionOrEquals)
        }

        switch first {
        case 0x7C, 0x26, 0x3B, 0x28: // | & ; (
            return OperatorMatch(length: 1, effect: .startsCommand)
        case 0x29: // )
            return OperatorMatch(length: 1, effect: .endsSubshell)
        case 0x3E, 0x3C, 0x3D: // > < =
            return OperatorMatch(length: 1, effect: .redirectionOrEquals)
        default:
            return nil
        }
    }

    private static func isWordDelimiter(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x20, 0x09, 0x0A, 0x0D, // whitespace
             0x22, 0x27, 0x60, 0x24, // " ' ` $
             0x7C, 0x26, 0x3B, 0x3C, 0x3E, 0x28, 0x29: // | & ; < > ( )
            true
        default:
            false
        }
    }

    private static func isIdentifierStart(_ unit: UInt16) -> Bool {
        (unit >= 0x41 && unit <= 0x5A)
            || (unit >= 0x61 && unit <= 0x7A)
            || unit == 0x5F
    }

    private static func isIdentifierContinue(_ unit: UInt16) -> Bool {
        isIdentifierStart(unit) || isDigit(unit)
    }

    private static func isIdentifier(units: [UInt16], start: Int, end: Int) -> Bool {
        guard start < end, isIdentifierStart(units[start]) else { return false }
        var index = start + 1
        while index < end {
            if !isIdentifierContinue(units[index]) {
                return false
            }
            index += 1
        }
        return true
    }

    private static func isDigit(_ unit: UInt16) -> Bool {
        unit >= 0x30 && unit <= 0x39
    }

    private static func isHexDigit(_ unit: UInt16) -> Bool {
        isDigit(unit)
            || (unit >= 0x41 && unit <= 0x46)
            || (unit >= 0x61 && unit <= 0x66)
    }

    private static func isSpecialParameter(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x40, 0x2A, 0x23, 0x3F, 0x2D, 0x24, 0x21: // @ * # ? - $ !
            true
        default:
            false
        }
    }

    private static func isNumber(units: [UInt16], start: Int, end: Int) -> Bool {
        let length = end - start
        guard length > 0 else { return false }
        if length > 2,
           units[start] == 0x30,
           units[start + 1] == 0x78 || units[start + 1] == 0x58
        {
            var index = start + 2
            while index < end {
                if !isHexDigit(units[index]) {
                    return false
                }
                index += 1
            }
            return true
        }
        var index = start
        while index < end {
            if !isDigit(units[index]) {
                return false
            }
            index += 1
        }
        return true
    }

    private static func asciiString(
        units: [UInt16],
        start: Int,
        end: Int,
        maxLength: Int
    ) -> String? {
        let length = end - start
        guard length > 0, length <= maxLength else { return nil }
        for index in start ..< end where units[index] >= 0x80 {
            return nil
        }
        return String(decoding: units[start ..< end], as: UTF16.self)
    }
}

extension ShellSyntaxHighlighter {
    @MainActor
    static func attributedString(
        for text: String,
        highlighted: Bool,
        font: UIFont,
        emphasizedFont: UIFont,
        paragraphStyle: NSParagraphStyle
    ) -> NSAttributedString {
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: UIColor.codeText,
                .paragraphStyle: paragraphStyle,
            ]
        )
        guard highlighted else { return attributed }

        for token in tokenize(text) {
            attributed.addAttribute(.foregroundColor, value: token.kind.color, range: token.range)
            if token.kind == .keyword {
                attributed.addAttribute(.font, value: emphasizedFont, range: token.range)
            }
        }
        return attributed
    }
}

extension ShellSyntaxHighlighter.TokenKind {
    @MainActor
    var color: UIColor {
        switch self {
        case .comment: .codeComment
        case .string: .codeString
        case .variable: .codeVariableBuiltin
        case .keyword: .codeKeyword
        case .property: .codeProperty
        case .function: .codeFunction
        case .number: .codeNumber
        case .operator: .codeOperator
        }
    }
}
