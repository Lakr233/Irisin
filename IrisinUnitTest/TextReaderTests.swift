import Foundation
@testable import irisin
import Testing
import UIKit

@MainActor
struct TextReaderTests {
    private struct SlicedToken: Equatable {
        let text: String
        let kind: ShellSyntaxHighlighter.TokenKind
    }

    private func slicedTokens(in text: String) -> [SlicedToken] {
        let ns = text as NSString
        return ShellSyntaxHighlighter.tokenize(text).map { token in
            SlicedToken(text: ns.substring(with: token.range), kind: token.kind)
        }
    }

    @Test func shellHighlighterRecognizesCommentsStringsVariablesAndKeywords() {
        let script = #"""
        #!/bin/sh
        set -e
        FOO="hello $USER and ${HOME} \"ok\""
        export BAR=0755
        if [[ -n "$1" ]]; then
            echo 'literal $NO_VAR' $'ansi\n\'quote\'' `uname -s`
            /bin/chmod 644 /tmp/test 2>&1
        fi
        """#

        let tokens = slicedTokens(in: script)
        #expect(tokens.contains(SlicedToken(text: "#!/bin/sh", kind: .comment)))
        #expect(tokens.contains(SlicedToken(text: "set", kind: .function)))
        #expect(tokens.contains(SlicedToken(text: "FOO", kind: .property)))
        #expect(tokens.contains(SlicedToken(text: "$USER", kind: .variable)))
        #expect(tokens.contains(SlicedToken(text: "${HOME}", kind: .variable)))
        #expect(tokens.contains(SlicedToken(text: #" \"ok\"""#, kind: .string)))
        #expect(tokens.contains(SlicedToken(text: "export", kind: .function)))
        #expect(tokens.contains(SlicedToken(text: "BAR", kind: .property)))
        #expect(tokens.contains(SlicedToken(text: "0755", kind: .number)))
        #expect(tokens.contains(SlicedToken(text: "if", kind: .keyword)))
        #expect(tokens.contains(SlicedToken(text: "[[", kind: .keyword)))
        #expect(tokens.contains(SlicedToken(text: "$1", kind: .variable)))
        #expect(tokens.contains(SlicedToken(text: "]]", kind: .keyword)))
        #expect(tokens.contains(SlicedToken(text: "then", kind: .keyword)))
        #expect(tokens.contains(SlicedToken(text: "echo", kind: .function)))
        #expect(tokens.contains(SlicedToken(text: "'literal $NO_VAR'", kind: .string)))
        #expect(tokens.contains(SlicedToken(text: #"$'ansi\n\'quote\''"#, kind: .string)))
        #expect(tokens.contains(SlicedToken(text: "`uname -s`", kind: .string)))
        #expect(tokens.contains(SlicedToken(text: "/bin/chmod", kind: .function)))
        #expect(tokens.contains(SlicedToken(text: "644", kind: .number)))
        #expect(tokens.contains(SlicedToken(text: "2", kind: .number)))
        #expect(tokens.contains(SlicedToken(text: ">&", kind: .operator)))
        #expect(tokens.contains(SlicedToken(text: "1", kind: .number)))
        #expect(tokens.contains(SlicedToken(text: "fi", kind: .keyword)))
    }

    @Test func shellHighlighterProducesExactUTF16RangesAcrossUnicode() {
        let script = "# 🚀 注释 résumé\necho \"🎉 $USER 中文\" && exit 0\n"
        let ns = script as NSString
        let tokens = ShellSyntaxHighlighter.tokenize(script)

        for token in tokens {
            #expect(token.range.location >= 0)
            #expect(token.range.location + token.range.length <= ns.length)
        }

        let pairs = tokens.map { SlicedToken(text: ns.substring(with: $0.range), kind: $0.kind) }
        #expect(pairs == [
            SlicedToken(text: "# 🚀 注释 résumé", kind: .comment),
            SlicedToken(text: "echo", kind: .function),
            SlicedToken(text: "\"🎉 ", kind: .string),
            SlicedToken(text: "$USER", kind: .variable),
            SlicedToken(text: " 中文\"", kind: .string),
            SlicedToken(text: "&&", kind: .operator),
            SlicedToken(text: "exit", kind: .function),
            SlicedToken(text: "0", kind: .number),
        ])
    }

    @Test func shellHighlighterSkipsOversizedInputs() {
        let huge = String(repeating: "echo 1\n", count: 100)
        #expect(ShellSyntaxHighlighter.tokenize(huge, maxUTF16Length: 64).isEmpty)
        #expect(!ShellSyntaxHighlighter.tokenize(huge, maxUTF16Length: 1024).isEmpty)
    }

    @Test func lineStartsHandlesEmptyTrailingNewlineCRLFAndUnicode() {
        #expect(TextReaderController.lineStarts(in: "") == [0])
        #expect(TextReaderController.lineStarts(in: "hello") == [0])
        #expect(TextReaderController.lineStarts(in: "a\nb") == [0, 2])
        #expect(TextReaderController.lineStarts(in: "a\n") == [0, 2])
        #expect(TextReaderController.lineStarts(in: "a\r\nb\r\n") == [0, 3, 6])
        #expect(TextReaderController.lineStarts(in: "🚀\nb") == [0, 3])
    }

    @Test func textReaderControllerWrapToggleAndAccessibilityLabels() {
        let controller = TextReaderController(
            title: "postinst",
            text: "#!/bin/sh\necho \"hello world\"\n",
            language: .shell
        )
        controller.loadViewIfNeeded()

        #expect(!controller.textView.isEditable)
        #expect(controller.textView.isSelectable)
        #expect(!controller.isLineWrappingEnabled)
        #expect(!controller.textView.textContainer.widthTracksTextView)
        #expect(controller.textView.showsHorizontalScrollIndicator)

        #expect(!controller.gutterView.isAccessibilityElement)
        #expect(controller.gutterView.accessibilityElementsHidden)

        let items = controller.navigationItem.rightBarButtonItems ?? []
        #expect(items.count == 2)
        #expect(items[0].accessibilityLabel == String(localized: "Share"))
        #expect(items[1].accessibilityLabel == String(localized: "Wrap Lines"))
        #expect(!items[1].isSelected)

        controller.toggleLineWrapping()
        #expect(controller.isLineWrappingEnabled)
        #expect(items[1].isSelected)
        #expect(controller.textView.textContainer.widthTracksTextView)
        #expect(!controller.textView.showsHorizontalScrollIndicator)

        controller.toggleLineWrapping()
        #expect(!controller.isLineWrappingEnabled)
        #expect(!items[1].isSelected)
        #expect(!controller.textView.textContainer.widthTracksTextView)
        #expect(controller.textView.showsHorizontalScrollIndicator)
    }

    @Test func queuePackageControllerDetectsShellShebangs() {
        for shell in ["sh", "bash", "dash", "ash", "zsh", "ksh"] {
            #expect(QueuePackageController.language(of: "#!/bin/\(shell) -e\necho hi\n") == .shell)
            #expect(QueuePackageController.language(of: "#!/usr/bin/env \(shell)\necho hi\n") == .shell)
        }
        #expect(QueuePackageController.language(of: "echo without shebang\n") == .shell)
        #expect(QueuePackageController.language(of: "#!/usr/bin/perl\nprint 1;\n") == nil)
        #expect(QueuePackageController.language(of: "#!/usr/bin/env python3\nprint(1)\n") == nil)
    }
}
